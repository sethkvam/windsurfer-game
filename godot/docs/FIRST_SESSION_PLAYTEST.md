# First-session playtest protocol

This protocol produces anonymous, local evidence for the six first-session
milestones. It is intentionally small enough for the three-person team to run
without a research platform or participant account.

## Who and how many

Run at least three sessions with people who have not played the current build
or learned its controls. One team member may silently observe. Do not explain
controls, menu locations, sailing technique, or the intended route during the
session; the shipped interface and tutorial must carry that load.

Do not record a participant name, email, account, voice, or screen. The game
stores only first-success times, which milestone remained incomplete, and
wipeout counts by reason.

## Run a session

1. Launch `./go.sh` on a fresh local profile or deliberately reset progress.
2. In the activity selector, choose **Record a first-session playtest locally**.
3. Give the player only this written goal: “Get moving, tack, recover after a
   fall, find and clear the next gate, finish an event, and land any trick.”
4. Stay silent. The player may use the tutorial, settings, and activity selector
   without restriction.
5. Let the recording complete automatically, or choose **End and save** when
   the player stops or asks for help.

On returning to the activity selector, confirm the receipt says the report was
saved locally. It also names the first incomplete milestone when the session
ended early. If persistence is unavailable, the receipt says the result was not
saved; do not count that run until its evidence is captured successfully.

Each successfully saved JSON report is written under the Godot user-data
`playtests` directory. It
contains a schema version, the six ordered milestones, each first-success time
in milliseconds (or `null`), the first incomplete failure point, and (from
schema 2) a count of wipeouts by reason, such as `Rig contact`. Reports
contain no identity, account, network, or provider fields.

## Decide whether to tune

Review at least three reports together. Treat a problem as repeated only when
two or more independent sessions share the same failure point or show the same
clear timing outlier. Keep the original reports with the decision note.

- If acceleration repeatedly fails, revise the initial control prompt before
  changing physics.
- If tacking repeatedly fails in Accessible mode, first clarify trim/turn
  feedback; change Accessible assist values only if the action remains blocked.
- If recovery repeatedly fails, clarify the automatic recovery state and reset
  fallback.
- If gate discovery or event completion repeatedly fails, improve objective and
  world guidance rather than adding telemetry.
- If trick discovery repeatedly fails, clarify the basic jump/grab invitation
  without exposing advanced scoring detail.

Do not tune from one participant's preference. After any evidence-backed
change, preserve the reports, record the repeated finding and exact adjustment
in this file, rerun the same protocol with fresh players, and run
`./godot/scripts/validate.sh`.

## Evidence log

Automated tests verify the recorder and event wiring, but they are not usability
evidence and must not be counted as new-player observations.

### Candidate session 1 — 2026-08-30

- Local report: `playtest-1788108756-8045.json`
- Build status: pre-control-revision baseline; retained for comparison but not
  counted toward the revised build's three required sessions
- Participant eligibility: pending operator confirmation that the participant
  had not played the current build or learned its controls and received no
  verbal coaching
- Completion: incomplete
- First incomplete milestone: event finish
- First successes: accelerate 3.690 s; recover 18.651 s; tack 58.728 s; gate
  70.285 s; trick 122.758 s; event finish not observed
- Decision: this isolated report motivated no evidence claim. The subsequent
  product-directed control revision changed the default W/S semantics and
  added a live wind/control map, so collect three fresh independent qualified
  sessions on the revised build before reviewing repeated failure points or
  clear timing outliers.

### Reported gameplay checks — 2026-10-01

- Finding: the sail disappeared during gameplay. The user reported no other new
  findings from these checks.
- Evidence: user report; no video was captured. Build, camera mode, triggering
  action, and reproduction frequency have not been recorded.
- Follow-up: [A22: sail visibility](../../.scratch/architecture-review/issues/22-sail-visibility.md).
  Establish reproduction steps and verify a fix. A later clip showing the camera mode and the actions just
  before the disappearance would help narrow the cause.
- Milestone status: the owner confirmed completion of the required qualifying
  uncoached new-player sessions and authorized closing A1 on 2026-10-01.
  Per-session timings were not supplied in this thread. The sail-visibility
  follow-up remains open as A22.

### Sail visibility follow-up — 2026-10-02

- Evidence: an owner screen recording (30 s, chase view) shows only the sail
  canopy vanishing while the mast, boom, battens, and windsock stay visible.
  It happens near spawn after a trick bail and returns once the rider sails
  away.
- Cause: the ocean reads the depth texture, so it renders as a transparent
  draw sorted by its AABB centre at the world origin. When the origin is
  nearer the camera than the sail, as when riding away from it near spawn, the
  ocean draws after the transparent canopy and covers it.
- Fix: the ocean material draws before other transparent surfaces
  (`render_priority = -1`). Rendered captures facing away from and toward the
  origin, and during a wipeout, show the canopy correctly. A22 is closed.

### Camera after Rematch — 2026-10-02

- Evidence: an owner screen recording shows the view inside the sail for the
  countdown after Rematch (1.5–4.5 s), recovering once play starts.
- Cause: a respawn reset the rider stance to the board centreline, directly
  behind the mast, and only the first simulation tick moved the rider out to
  the sailing stance. The countdown is paused, so it showed the unsettled pose:
  the rider stood inside the canopy, and the rider-eye camera, which snaps to
  the rider's eye, sat inside the sail. The chase camera itself snapped
  correctly behind the rider.
- Fix: `RiderSim.reset_to_spawn()` settles the stance for one second of
  simulated time before the countdown is shown. `first_person_test` checks
  that the respawned rider-eye camera starts outside the sail's contact volume.
  Rendered chase and rider-eye captures of the Rematch countdown show the
  rider beside the rig. A23 is closed.
