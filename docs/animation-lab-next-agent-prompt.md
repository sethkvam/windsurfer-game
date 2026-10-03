# Animation Lab: next-agent initialization prompt

> **Status (2026-10-02):** The Sail Grab milestone this prompt assigns is done.
> It was completed in worktree `t3code-cddca1b2`; the lab is merged on `main`.
> The prompt is kept as a record of the request. For current state, gaps and
> next recommendations, start from the
> [handoff](animation-lab-handoff.md#adopted-sail-grab).

Original prompt, used to start the Sail Grab session:

```text
Continue Windfall's Animation Lab workstream in:
/Users/kvams/.t3/worktrees/windsurfer-game/t3code-07ae5625

Read docs/animation-lab-handoff.md, docs/animation-lab.md, and
godot/docs/IMPLEMENTATION_CONTRACT.md before editing. Follow the active AGENTS.md
instructions. Inspect branch, status, and existing diffs first.

At handoff the branch was t3code/tricks-animation-suite, based on
1586191534c336158ac83baee0aa5cb8e40559bd. All Animation Lab implementation and
evidence are UNCOMMITTED in this worktree. Preserve those changes and UID files.
A fresh checkout from HEAD will not contain the lab. The primary checkout is on
a different branch; continue here. No commit, push, or PR is requested by this
prompt.

Context:
The user asked for an animation inspection/editing suite inspired by
https://x.com/trq212/status/2105849295580889208. A native Godot lab now provides
23 motions, reference/working-copy views, deterministic 60 Hz scrubbing,
slow motion, phase/frame steps, synchronized cameras, authored/fallback rigs,
pose offsets, shared response controls, .tres persistence, and capture bundles.
Launch it with ./animation-lab.sh. The locally verified engine is Godot 4.7.2.

Your next milestone is one polished Sail Grab carried from baseline comparison
through a candidate resource to actual gameplay and regression verification.
Make concrete local progress on that bounded milestone. Begin by inspecting
the baseline, describing the specific visible improvement, and saving evidence.
Prefer per-pose offsets before global parameters. The existing exaggerated
sample captures demonstrate editing; they are not proposed final animations.

Before adopting a profile with nonempty offsets, repair the tests in
godot/tests/animation_lab_test.gd that assume pose_offsets.is_empty(). Compare
independent resources and reset results against saved baseline values, and
choose distinct bounded edit values. Preserve the isolation, persistence,
reset, deterministic replay, and changed-pose assertions.

The runtime profile is godot/player/rider_animation_defaults.tres; it still
contains the original defaults. Export a reviewed candidate there, inspect its
diff, then restart ./go.sh from this worktree to verify it in gameplay. The
resource is preloaded and does not hot-reload. Parameter edits need no Blender
rebuild. Record exactly which profile the game used.

Respect the current ownership: RiderSim owns RiderStance and gameplay state;
WindSurfer is the scene adapter; a bound RiderPresentation renders without
advancing the stance. Standalone lab presentation owns its preview stance.
Tuning can affect contact/support and physics. Keep headless/displayed behavior
consistent, inputs through RiderIntent, and timing/scoring with their owners.

Lab scenarios supply synthetic frames and staged flight heights. They do not
prove input, flight physics, scoring, or actual trick completion. Verify Sail
Grab entry, hold, release, landing, and return to sailing in actual gameplay,
with normal-speed and close views. Add a small intent-driven scenario only if
needed for reproducibility; identify staged starting conditions/forced events
and keep profile/input persistence isolated. Inspect authored/fallback rigs and
relevant adjacent motions; broaden mode/direction coverage for shared changes.

Use the focused lab test and native capture driver documented in the handoff.
Run ./godot/scripts/validate.sh after adopting/changing shared runtime tuning,
and git diff --check before finishing. Existing logs show 46 focused cases in
10.87s, 27 native captures in 5.47s, and full validation in 72.83s. The full suite
predates final preview refinements and used original defaults; none of those
results verifies a new candidate. Report current evidence and elapsed times.

Preserve selected before/after captures and their .tres/.json companions; keep
large exploratory output in temporary storage. Update the handoff/operator
guide with the adopted profile, reproduction steps, verification, and gaps.
Distinguish agent-operated automation/rendering from human controller feedback.

Use supported Godot built-ins and current version-compatible official docs.
Use $progress-check for work exceeding 15 minutes or multiple milestones.
Do not spawn agents unless separately authorized. Use narrow sandbox approval
for native graphics/localhost tests if required; report actual blockers.

Keep later ideas separate: Try draft in game, entry/hold/release curves, and
broader transition polish are recommendations, not this milestone's scope.
```
