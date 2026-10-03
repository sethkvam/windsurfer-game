# Windfall task backlog

## Next milestone

A new player can launch Windfall, learn the core controls, complete an event,
earn a result, and find that result retained after restarting the game.

Status: Completed. The owner confirmed the qualifying new-player playtests and
authorized closing A1 on 2026-10-01. Follow-up work is tracked in the engineering
backlog, including the reported sail-visibility bug (A22).

Work through these tasks in priority order. Do not add more modes, weapons,
environments, or networking infrastructure until the milestone is complete.

## 1. Build an interactive first-session tutorial

Status: Completed and verified. The tutorial now advances from canonical
telemetry and gameplay events, supports skip/restart/settings replay, adapts
device and realism guidance, and exposes optional technique detail. Focused,
presentation-integration, full-suite, runtime-smoke, and rendered-capture checks
passed.

Replace the temporary, time-based controls card with contextual objectives that
teach the player while they sail.

Acceptance criteria:

- Guide the player through accelerating, trimming the sail, turning, tacking,
  recovering from a wipeout, clearing a gate, and landing one basic trick.
- Advance each step from observed gameplay state, not timers alone.
- Allow the tutorial to be skipped, restarted, and replayed from the settings
  or activity-selection interface.
- Adapt prompts to the active input device and sailing-realism setting.
- Keep advanced explanations optional so experienced players can start quickly.

## 2. Add activity selection and complete match flow

Status: Completed and verified. Startup now presents all five activities with
objectives and player requirements. A single activity director owns countdown,
exclusive rule/HUD activation, local bot authority, results, rematch, exit, and
the handoff from a selected multiplayer activity to explicit connection setup.
Focused lifecycle/HUD/director/authority tests, integration smoke, full-suite,
runtime, and rendered-selector checks passed.

Create a clear entry point for Freeride, Windward Circuit, Gale Run, Storm
Crown, and Warboard without requiring players to discover the F2 networking
panel.

Acceptance criteria:

- Present every activity with a short objective, player-count requirement, and
  start action.
- Make supported activities playable solo with bots where appropriate.
- Provide a complete `selection -> countdown -> play -> results -> rematch or
  exit` flow.
- Keep hosting and joining explicit, but separate connection setup from activity
  discovery.
- Ensure only the selected activity's HUD and rules are active during play.
- Keep Freeride untimed, with results shown only when the rider chooses End
  session; gameplay jump input must keep the session active.

## 3. Persist a small player profile and challenges

Status: Completed and verified. A schema-v1 local profile atomically stores
settings, Rider Lab choices, course bests, and the freestyle high score with
backup recovery and safe defaults. Three event-driven challenges unlock the
existing Retro Wave outfit, Aqua Circuit board, and Ultraviolet sail. The
activity selector opens a local-only progress screen with a deliberate
two-step reset. Focused model/HUD/director tests, integration smoke, full-suite,
runtime, and rendered-progress checks passed.

Retain meaningful accomplishments and presentation choices across launches
without introducing accounts or cloud services.

Acceptance criteria:

- Save course personal bests, highest freestyle score, settings, and Rider Lab
  selections locally.
- Use a versioned, recoverable save format with safe defaults for missing,
  corrupt, and future-version data.
- Add a small initial set of explicit challenges based on existing mechanics.
- Use challenge completion to unlock selected existing liveries or outfits;
  unlocks must remain cosmetic.
- Provide an in-game way to inspect progress and deliberately reset local data.

## 4. Add controller support and input remapping

Status: Completed and verified. Sailing, tricks, combat, activity selection,
connection setup, settings, Rider Lab, and Warboard now have gamepad paths.
Steering and sail trim use analog sticks with configurable paired dead zones.
A persistent schema-v1 controls screen remaps keyboard, mouse, gamepad button,
stick, or trigger bindings, preserves the other device, rejects conflicts, and
restores project defaults. Tutorial and HUD hints follow the last-used device
and live remaps. Focused model/HUD/director tests, integration smoke,
full-suite, runtime, and rendered-controls checks passed.

Make the board-sports control model comfortable on a gamepad and configurable
for different players.

Acceptance criteria:

- Add gamepad bindings for sailing, tricks, combat, menus, and Warboard.
- Support analog steering and sail trim with configurable dead zones.
- Switch tutorial and interface glyphs between keyboard/mouse and controller
  based on the most recently used device.
- Allow gameplay actions to be remapped and reset to defaults.
- Ensure all menus can be navigated without a mouse and retain existing
  keyboard/mouse behavior.

## 5. Run playtests and simplify handling feedback

Status: Completed. Implementation and automated validation are complete, and
the owner confirmed completion of the required uncoached new-player sessions
on 2026-10-01. Gameplay checks yielded no new handling or tutorial findings;
the reported disappearing sail is tracked separately as A22. W now pushes
the sail away, S pulls it toward the rider, A/D pivot the board, and a live side
map shows how wind direction and strength combine with sail position and board
pivot. The earlier anonymous candidate report is retained as a pre-revision
baseline but cannot qualify the revised build. The default HUD is focused,
advanced sailing diagnostics are behind a persistent Instrumented HUD setting,
and the activity selector can start/end an anonymous local recording of
first-success times and the first incomplete milestone, with an honest
saved/not-saved receipt in the selector. The checked-in playtest protocol
guides future evidence-based Accessible handling and tutorial tuning.
Automated event tests and pre-revision reports are explicitly not counted as
current player evidence.

Use structured player evidence to tune the first-session experience before
expanding the game's feature set.

Acceptance criteria:

- Observe whether new players can accelerate, tack, recover, find the next gate,
  finish an event, and discover a trick without verbal coaching.
- Record time-to-first-success and the failure point for each milestone.
- Tune Accessible handling and tutorial feedback from repeated findings rather
  than isolated preference.
- Introduce a focused default HUD and place advanced sailing telemetry behind an
  optional instrumented-HUD setting.
- Re-run the complete Godot validation suite and runtime smoke after resulting
  changes.

See `godot/docs/FIRST_SESSION_PLAYTEST.md` for the exact local protocol and
evidence boundary.

## Engineering backlog

The [Local Markdown tracker](.scratch/README.md) holds the architecture review's
A1–A26 and the [Animation Lab follow-ups](.scratch/animation-lab/README.md) as
individual issues. Findings and historical
resolution evidence remain in [the review](docs/ARCHITECTURE_REVIEW.md).

The first-session milestone and networking actions A8–A10 are complete. Continue
with [A11: synchronize weather and simulation time](.scratch/architecture-review/issues/11-multiplayer-weather-clock.md),
then [A24: recovery rig-contact deadlock](.scratch/architecture-review/issues/24-recovery-rig-deadlock.md),
following the review's suggested priority order.
