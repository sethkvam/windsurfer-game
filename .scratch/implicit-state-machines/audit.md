# Implicit state machines: audit

Date: 2026-11-06, at commit 6083510. Read-only audit. No game code was changed.

## What this covers

**Implicit state machine.** Behaviour that changes over time by mode or phase, but has no single named state with declared transitions. In practice it looks like one of these:
- flag combinations where only some are legal
- timers that stand for phases
- sentinel values (`-1`, `""`, `null`, `INF`)
- phase strings compared in `if` chains
- state split across objects or carried over signals
- latches whose meaning depends on call order
- a declared enum that leaks, because side flags add sub-states it doesn't list

[ADR 0001](../../docs/adr/0001-maneuver-phases.md) is the precedent. It took the change of sides, which had been smeared across `RigBodyContact`, `RiderSim` and stance flags, and made it one declared `ManeuverSequence`.

**Method.**
- 12 Opus 5.5 subagents at xhigh effort read all ~31k lines of game GDScript (120 files outside `tests/`), split by subsystem. Each read every line of its slice.
- The Blender and audio Python tools are one-shot batch scripts with no runtime state.
- I deduplicated the reports, merged findings that several agents reached on their own, and re-read the source for the highest-severity claims:
  - `wind_field.gd:115`
  - `trick_controller.gd:151-179`
  - `input_remap_hud.gd:219`
  - `mode_authority.gd:138`
  - `rider_sim.gd:616-630`

  All five hold.

**Evidence levels.**
- **Probe**: reproduced by a scratch Godot run.
- **Traced**: the code path was followed statically.
- **Suspected**: plausible, not followed through.

Line numbers are as of 6083510.

---

## Part 1: Needs design thought

These are the state machines whose fix is a modelling decision, not a patch. Several agents found each one independently. That is the strongest signal that the state is genuinely smeared.

### 1. Pause and modal ownership

**Done (2026-11-06):** made explicit as the `Pause` autoload ([ADR 0002](../../docs/adr/0002-one-pause-owner.md)), on `refactor/pause-and-modals`. Decisions:
- Settings pauses solo play, including a solo authority match, and opens as an overlay online.
- Esc during a countdown holds the countdown.
Four agents found this independently (UI, gameplay, network, tools).

**What it is.** `get_tree().paused` is one bool with five writers, and none of them knows about the others:
- `ActivityDirector`. It re-pauses every `_process` outside play (`activity_director.gd:74`) and sets `paused = phase != "play"` on every snapshot (`:241`).
- `GameHUD` Settings and Rider Lab (`game_hud.gd:199-216`, `_settings_owns_pause`).
- `PhotoMode` (`photo_mode.gd:105,126`).
- `PlaytestStudio` (`playtest_studio.gd:255-260`).
- `photo_mode.gd:75` and `event_toast.gd:55` also *read* it as "is a menu open".

On top of the pause bool, overlays are independent `visible` flags on CanvasLayers 20, 24, 30, 40, 45 and 120, each grabbing focus on its own.

**What goes wrong (traced):**
- **Settings left open over a live game.** Press Esc during a countdown. The countdown keeps ticking on the wall clock, and at play `:241` unpauses while Settings is still open and holds focus on Art Style. Space is both `ui_accept` and `jump`, so every jump also cycles the art style. A Skill trial can time out while the player is in Settings.
- **Closing Settings leaks physics ticks.** Closing Settings during selection, countdown or results unpauses for at least one physics tick before the director re-pauses. This breaks "each attempt starts from the same conditions".
- **Esc leaves the remap overlay up.** Settings → Remap → Esc closes Settings and unpauses, but the remap overlay (layer 45) stays up while the rider sails.
- **Settings opens hidden.** At the selector, under Profile, or under the lobby, Settings opens *beneath* those panels and still steals keyboard focus.
- **Photo mode and Settings disagree about online pausing.** Photo mode refuses to pause online; Settings pauses online anyway. In Solo authority activities the bridge (`PROCESS_MODE_ALWAYS`) keeps stepping the match clock and bot while paused.

**Shape of a fix.** Keep a set of pause reasons with `paused = not reasons.is_empty()`, plus a modal stack that owns Esc routing and restores focus on pop. "Photo mode can't pause the room" becomes a declared guard rather than an `is_online()` check.

**Open questions.**
- Should Settings pause at all when an authority clock is running (online, or Solo Gale Run / Storm Crown)?
- Should Esc during a countdown be refused, or should it hold the countdown?

**Files:** `gameplay/activity_director.gd`, `ui/game_hud.gd`, `ui/photo_mode.gd`, `ui/input_remap_hud.gd`, `ui/profile_hud.gd`, `tools/playtest_studio/playtest_studio.gd`.

---

### 2. Rider contact phase: water, air, rail

**Done (2026-11-06)** on `refactor/contact-phase`:
- `RiderSim.contact_phase` is WATER, AIR or RAIL.
- Touchdown resolves the air before any new pop.
- A wipeout ends that tick's ride.

Decisions:
- A rail is part of the air: the trick chain banks on the next clean water landing.
- Landing on a rail saves a bad rotation instead of bailing.
Three agents found this (rider sim, tricks/VFX, presentation).

**What it is.** Whether the board is on the water, in the air or on a rail is spread across several places:
- RiderSim: `is_airborne`, `intentional_air`, `_dry_time`, `landing_air_time`, `_grind_reacquire_cooldown`.
- TrickController: `opportunity_active`, `grinding`.
- Downstream, every consumer collapses it to a single `airborne: bool`.

The real states are: on water, crest separation (≤0.12 s), unintended air, intended air, grinding, and post-grind air. There is also a top-level mode dispatch: an if-chain of reset → wiped out → grinding → sailing.

**What goes wrong:**
- **A grind is treated as being on water (traced).** `_update_grinding_state` publishes `planing_factor=0, is_airborne=false`. The consequences:
  - Locking onto a rail fires `planing_changed(false)`, and touchdown fires `(true)` again. That plays the plane-exit/entry audio, haptics, the VFX plane burst and the camera impulse.
  - BoardVFX sprays, and FoamTrail lays wake foam on the water 2 m below the rail.
- **A bail at rail entry neither wipes out nor stops the grind (traced).** `try_begin_grind` returns `{acquired:false, bailed:true}`, and the caller checks only `acquired`. The next tick acquires the same rail. The player sees "trick bailed" followed by a normal grind.
- **A jump on the touchdown tick skips landing resolution (traced).** The jump branch precedes the landing branch (`rider_sim.gd:724` vs `:733`). An unsafe landing plus a jump on that one tick avoids the bail, and the old spin carries into the new pop. That is deterministic for bots, replays and network input.
- **A jump can start on the wipeout tick (traced).** `begin_wipeout` doesn't end the sailing tick. `_integrate_vertical` and `update_airborne` still run, so the rider can spend the whole recovery "airborne with a trick opportunity open".
- **Three clocks disagree.** The trick clock starts 0.22 s after leaving the water on a "launch", so Table Top's 0.9 s and the signature's 0.2 s are measured from detection, not takeoff.

**Shape of a fix.**
- RiderSim owns one `ContactPhase {WATER, AIR, RAIL}`, plus an intent flag on AIR. TrickController, BoardVFX, the planing latch, audio and the camera consume it.
- Make the mode dispatch an enum, so a mid-tick wipeout ends the tick.
- Resolve landing before any new pop.

This is ADR-sized. It touches `physics/` and RiderSim, so it falls under the `sim-reviewer` agent's scope.

**Open questions.**
- Is a rail an extension of air (trick scoring, combo) or its own contact? That decides whether grind exit "lands".
- Should a rail-entry bail wipe out (consistent with water) or deflect off the rail?

**Files:** `player/rider_sim.gd` (722-860, 247-406), `player/trick_controller.gd`, `player/wind_surfer.gd:182-196`, `player/board_vfx.gd`, `player/foam_trail.gd`.

---

### 3. The board turn sits beside ManeuverSequence: ADR 0001 is only half applied

**Done (2026-11-06)** on `refactor/board-turn`. The board turn now has a live CROSSED phase with declared exits, and ADR 0001 records them.
- A turn that falls back is cancelled.
- A turn that crosses but stalls completes after 4 s.
- Sheet-in ends once the rider holds steady.
- A cancelled turn's walk becomes a plain walk round.

Not addressed here, still open:
- Kind vs stage as the source of the phase
- the stage-3 rails-gate deadbands
- the leftover pre-ADR turn pose
Three agents found this (rider sim, stance, sailing).

**What it is.** ADR 0001 made `ManeuverSequence` own the *change of sides*. The board turn itself is still implicit:
- It lives in `RiderSim.maneuver` (`maneuver`, `maneuver_crossed`, `_maneuver_elapsed`, `maneuver_progress`, `stable_wind_side`).
- The phase is a projection of `RigBodyContact.stage`, an unnamed 0–6 int, rather than stored state.
- "Sailing normally" has three definitions:
  - RiderSim: `maneuver == NONE and stage == 0`
  - ManeuverSequence: `phase == SAILING`, which also waits for full sheet
  - the stance's `counterbalancing`
- SailingDynamics keeps its own rider-side latch, keyed off `sail_rotation_angle`. The ADR says the sequence uses the target angle, "never the rig angle".

**What goes wrong:**
- **A failed tack is reported as completed (traced; I re-read `rider_sim.gd:616-630`).** `maneuver_crossed` latches and is never cleared. The exit test checks only the wind angle, not that the rider ended on the far side. So heading up past head-to-wind and then falling back emits `maneuver_completed("tack")` with from-side == to-side, and the tutorial counts it.
- **No exit once crossed.** The 3.5 s timeout applies only *before* the cross. A gybe that crosses and keeps running deep stays GYBE indefinitely. Pumping is off, the harness can't hook, the sail is driven by `maneuver_progress`, and the HUD says "gybing". Only a wipeout or reset gets out. The code path is traced; how often this happens in play is suspected.
- **A cancelled tack keeps the TACK schedule.** Kind is upgraded but never downgraded, so a cancelled tack's walk uses FLAG instead of WALK's DRAW. The ADR says a walk round from standstill should DRAW (A34).
- **The SHEET_IN tail may never end (suspected).** It exits only when `sheeting == 1.0`. In near-overpowered wind the sheet-to-hold rule hunts around 85 % load, so the A35 limit becomes a permanent depower and the HUD shows "tack · sheet in".
- **The stage-3 rails gate depends on two deadbands (suspected).** `stance_side` uses 0.14 rad and `exit_side` uses 0.30 rad. Near head-to-wind the hands can transfer back and park the route in CARRY. The agent suggests this may explain the "walk unfinished" Rolling Swell case still open in the ADR table.
- **Leftover pre-ADR turn pose.** It is still keyed to RiderSim's turn clock (`rider_stance.gd:363-397`) and pulls the torso 0.48 m toward the mast after the walk has finished (suspected).
- **Dead wire.** `sailing_input.maneuver_crossed` is written but never read, leftover from the A35 patch.

**Shape of a fix.** Extend ADR 0001 to cover the turn:
- `ManeuverSequence`, or a sibling, owns turn phases `{APPROACH, CROSSED}` with declared exits: far side required, plus a timeout in CROSSED.
- Store Phase rather than deriving it from stage.
- Add a `Stage` enum for the route.
- Assert on illegal `(Kind, Phase)` pairs in `SCHEDULES`.
- Have everything read `sequence.phase` instead of `stage == 0`.

**Open questions.**
- What should a tack that falls back be: a cancelled tack, or a completed walk round?
- Should SHEET_IN end on a time or load bound instead of `sheeting == 1.0`?

**Files:** `player/rider_sim.gd:576-667`, `physics/maneuver_sequence.gd`, `physics/rig_body_contact.gd`, `physics/rider_stance.gd`, `physics/sailing_dynamics.gd:430-451`.

---

### 4. Activity session lifecycle

**Done (2026-11-06)** on `refactor/activity-session`:
- Each phase has declared entry actions (a table in `ActivityDirector._apply_snapshot`).
- Every attempt starts through one path, `_start_attempt`. A countdown or rematch runs it, and so does R in a local activity.
- The director owns the first ride: its card and its gate practice.
- Ghosts save at the finish gate.
- A declared `recovery_completed` event replaces the phase-string latches. As decided, a reset aborts a Recovery.
Three agents found this (gameplay, UI, network).

**What it is.** `ActivityController` has explicit phase strings: selection, countdown, play, results. Everything else is inferred:
- Entry actions run in `ActivityDirector._apply_snapshot` by diffing against `_previous_phase` / `_previous_activity_id`.
- Session state is spread across `_session`, `_conditions_activity_id`, `_tutorial_session`, `_tutorial_starting` and `_connection_setup`.
- Phase strings are re-typed in about 10 files.
- "countdown" also means "awaiting host".

**What goes wrong:**
- **The first-ride tutorial is split across two states (traced).** The default path is Freeride Solo, which is auto-focused. It shows the tutorial card, but gate practice is off (`_tutorial_session=false`). The card stalls at "Sail through the highlighted gate" forever. The reverse also happens: Skip/Dismiss hides the card but leaves gate beacons up for the session.
- **Ghost recording is lost across the results pause (traced).** The lap completes, results pause the tree synchronously, and GhostDirector (pausable, polling `lap_active`) never sees the edge.
  - On rematch, the saved ghost's last frame streaks back to spawn.
  - On exit from Slalom or Daily, `record_changed` drops the recording. The best *time* is saved but the ghost isn't, so the Daily shows no ghost. CONTEXT.md promises one per day.
- **Restart paths diverge (suspected design gap).** Rematch re-pins wind, sea time and the shift pattern. R (`run_reset`) restarts the lap or trial without re-pinning, so a reset attempt sails different gusts.
- **"Recovery completed" is re-derived from phase strings in three places (traced, three agents).** `reset_to_spawn` emits `"riding"`, so pressing R during a wipeout, or any activity reset, counts as a completed Recovery. It advances the `recover-three-times` challenge (which unlocks `sail:ultraviolet`) and the playtest "recover" milestone. Related: RiderSim's `RecoveryPhase` enum crosses the event bus as strings that the stance, audio, profile, playtest, tutorial and recovery feedback each re-parse.
- **A Skill trial's start speed depends on call order (traced).** `start()` sets the velocity, `_reset_player` zeroes it, and `run_reset` restores it. That works only because of the emit order.

**Shape of a fix.**
- An `ActivitySession` owns the phase, applied conditions, tutorial flag and connection state.
- A per-phase entry/exit action table (like `SCHEDULES`) and one declared restart path.
- Close the ghost recording on `lap_completed`.
- RiderSim emits a declared `recovery_ended(completed: bool)`.

**Open questions.**
- Does a reset abort a Recovery or complete it? CONTEXT.md says Recovery is *automatic*, which suggests abort.
- Should R re-pin conditions the way Rematch does?
- Should the first ride be one state owned by the director?

**Files:** `ui/activity_controller.gd`, `gameplay/activity_director.gd`, `gameplay/ghost_director.gd`, `ui/tutorial_controller.gd`, `ui/hud/tutorial_card.gd`, `gameplay/skill_trial_director.gd`, `gameplay/profile_director.gd:161-167`, `gameplay/playtest_director.gd:129-141`.

---

### 5. Match lifecycle and per-phase policy (authority)

**Done (2026-11-06)** on `refactor/match-phases`:
- One `Contract.phase_policy` table, shared by the room and the bridge.
- Only the host changes or restarts the activity.
- Results start the next round after `RESULTS_HOLD_MS`.
- Riders eliminated before a round are revived into it.
- A Warboard keeps its phase when a player leaves.
- The unused "lobby" phase is removed.

Still open:
- A results countdown in the HUD
- Gale Run's winner/scores mismatch (F7)
- the Warboard sun seat staying a bot after its human leaves
Two agents found this (modes/server, network).

**What it is.** There are three countdown implementations:
- Gale Run and Storm Crown each keep a phase string.
- Warboard's phase is *derived* from a clock argument in `ModeAuthority`.

What each phase allows (movement, combat, bot fire, pickups) is a set of `match_countdown` / `riders_frozen` gates in `native_game_server.gd`. The freeze predicate is duplicated in the bridge with a comment saying the two must match "exactly". `"lobby"` is a declared phase that nothing emits.

**What goes wrong:**
- **The Warboard phase flips to countdown mid-match (traced; I re-read `mode_authority.gd:138`).** `remove_player` passes `ends_at_ms` (−1 while active) as "now". A second human joining (which removes the solo bot) broadcasts a countdown snapshot to clients and briefly rejects moves.
- **Any peer can restart or cancel the room's match (traced).** Re-sending `join-mode` resets an active Gale Run or Storm Crown and bypasses the results-only rematch guard. `join-mode open-world` discards the match.
- **Frozen riders can be shot (traced).** In results, and in Warboard while active, the Squall bot still fires and damage still applies.
- **Results has no timeout.** Everyone stays frozen until someone sends a command.
- **The Gale Run winner and scores disagree (traced).** The winner comes from this round's times; the shown scores are session bests.
- **Roster rules are undeclared.** Riders eliminated at start sit the round out. If the sun-seat human leaves, Warboard's sun seat stays a bot for good, because only the storm seat is re-seated.

**Shape of a fix.** One `(mode, phase) → {movement, combat, bot_fire, pickups, rider_locked, marker_visible, input_kind}` table, shared by the server and bridge, next to `MATCH_PHASES`. Add:
- a stored phase and end time in place of derived ones
- one countdown owned by ModeAuthority
- a declared rule for who may change the room's mode

**Open questions.**
- Who may change the room's mode: the host only, or a vote?
- Should results auto-advance?
- Should late joiners and riders eliminated at start take part?

**Files:** `gameplay/modes/mode_authority.gd`, `gale_run_authority.gd`, `storm_crown_authority.gd`, `warboard_authority.gd`, `gameplay/native_game_server.gd:182-249`, `network/network_gameplay_bridge.gd:435-463`, `network/network_contract.gd:41`.

---

### 6. Who drives the host rider's transform (respawn and knockback)

**Done (2026-11-08)** on `refactor/host-rider-handback`, using the hand-back path the owner chose:
- `NativeGameServer.take_handback` returns what the room did to the locally simulated rider since its pose was written: a teleport (respawn, revive) or an impulse (knockback).
- The bridge applies it before writing the next pose.
- Remote riders snap on respawn.
- Replaced riders' bodies are released.
Modes/server agent, with the network agent concurring.

**What it is.** For the host's and the solo player's rider, `NativeGameServer` has two undeclared modes:
- **Simulated**: the room owns a RiderSim.
- **ExternallyDriven**: the bridge writes the transform every physics frame via `set_authority_transform`.

`clear_authority_transform` has no callers. Combat and Storm Crown hazards write into `players[*].transform` as if the room owned it.

**What goes wrong (traced):**
- **Respawn lands at the death position** on about 2 of 3 respawns. Snapshots run at 20 Hz against 60 Hz physics, so the next frame's `set_authority_transform` overwrites the sanctuary position with the frozen death position.
- **Knockback never reaches the host or solo rider.** That includes combat hits and Storm Crown's gust and wave hazards. In solo Storm Crown the hazards do nothing to the player.
- **Remote riders glide from their death spot to spawn** instead of snapping, because they have no teleport epoch.

**Shape of a fix.** A declared hand-back path: pending pose and impulse fields that the bridge consumes, or a teleport/epoch counter in the snapshot.

**Open question.** Should the host rider be simulated by the room like everyone else? That removes the mode entirely, at a cost in local feel.

**Files:** `gameplay/native_game_server.gd:255-272, 347-369`, `gameplay/combat/combat_authority.gd:380, 434-443`, `network/network_gameplay_bridge.gd:63-90, 440-463`, `network/remote_rider.gd`.

---

### 7. Connection lifecycle and bridge play mode

**Done (2026-11-09)** on `refactor/connection-lifecycle`:
- A refused hello ends the handshake: the client goes offline with the reason, and the host disconnects the peer.
- The room admits a rider before the session accepts it.
- The accept goes out before any snapshot.
- `go_offline(reason)` keeps the reason on the status.
- Host and Join replace a session without a transient "offline".
- One `_leave_session()` teardown runs however a session ends.
- A dropped multiplayer activity returns to the selector.
- A client follows its host's activity (owner's choice).
- The lobby closes when offline.
- In-session refusals show on the combat HUD.

Still open: the bridge's play mode is not yet a stored enum. It is still worked out from `_server`, `_solo_activity` and the session role.
Two agents found this (network, UI).

**What it is.** `MultiplayerSession` has a `Role` enum plus a `_status` string. The bridge adds "local" and "setup", giving a seven-value vocabulary with no single definition. The bridge's own mode (offline / setup / solo / hosting / client) is never stored. It is re-derived from `_server`, `_solo_activity`, `_pending_activity` and the role at about 8 sites.

**What goes wrong (traced):**
- **A rejected hello leaves the client stuck in "handshaking" forever.** This covers room full, protocol mismatch and a bad name. The host never disconnects the peer and the client never gives up.
- **The client gets a snapshot before the hello accept.** Ordering is: accept → `hello_received` → broadcast → send accept. As a visible result, "Host's sea: X" is overwritten by "Connected as peer N" and never comes back.
- **The client is half torn down when the host drops.** These stay behind:
  - remote riders, projectiles and pickups stay on screen
  - player physics stays off if the last snapshot froze it
  - ActivityDirector ignores the drop (`_connection_setup` was already cleared), so a paused countdown stays paused
- **Pressing Host or Join while connecting** causes a transient "offline" that exits the activity to selection while the session carries on.
- **The lobby is never hidden when going offline.** It overlaps the activity HUD. Async connection errors are overwritten by "Offline" in the same call stack, and in-session errors go to a label inside the hidden lobby.
- **A client and host on different activities leave the client in a paused countdown.** Snapshots for the host's activity are dropped.
- **`go_offline` resets the role before emitting `peer_left`,** so the host branch in `_on_peer_left` is dead.

**Shape of a fix.** One connection enum (including Failed and Rejected) with a transition table. The bridge's `_enter_mode(mode)` owns *all* teardown, and the session's offline path runs it. The session asks the server before accepting, sends the accept before any snapshot, and disconnects rejected peers.

**Files:** `network/multiplayer_session.gd`, `network/network_gameplay_bridge.gd`, `ui/multiplayer_hud.gd:61-94`, `gameplay/activity_director.gd:185-195`.

---

## Part 2: Clear bugs with an obvious fix

These came out of implicit state but don't need a design discussion.

**Fixed on `fix/implicit-state-top6` (2026-11-06):**
- B1 and B2: 9728219
- B3: a2d3927
- B5: 1ee93d6
- B4: 5752da4
- B14: b384c73

Each has a regression test that fails on the old code, except B14, which is a tool. For B14 the fixed probe changed the turn matrix. On Rolling Swell it went from 204/224 to 216/222, and every stall and unfinished walk disappeared. See the correction in ADR 0001.

**Fixed on `fix/implicit-state-remaining` (2026-11-06):**
- B6: ce4266d
- B7: 0de8e17
- B8: 5a70166
- B9: 4c6915b
- B10: a054a2d
- B11: c8c1aa7
- B12: 9c44cec
- B13: 66f6ac2
- B15: dea754c
- B16: 8746ecf

Every bug in Part 2 is now fixed. B11 and B13 were checked with probes rather than suite tests. For B15 the dead handler was removed, not connected, because every landing already reaches the camera through `water_impact`.

Still open: B3's mouse-wheel binding.

| # | Bug | Evidence | Fix | Files |
|---|---|---|---|---|
| B1 | **Wind shift compounds with every weather republish.** The transition "from" captures the *shifted* direction, which then gets shifted again. On the oscillating pattern: reported shift 11.8°, actual offset 149.8° at t=20 s. Affects Windward Circuit, Downwind Slalom, every Daily Circuit and Gale Run hosts. | **Probe**; I re-read `:115` | Capture `_regime_parameters_at(clock_time)` instead of `_parameters_at`. Add a test that republishes weather during a shift. | `physics/wind_field.gd:115` |
| B2 | **Wind and swell freeze after leaving a host.** The sample-time high-water mark isn't reset when the clock snaps to the host's. After leaving, the wind holds the host's last value until the local clock catches up (900 s in the probe). | **Probe** | Reset the high-water mark in `_follow_host_clock`. Replace the public `follows_host` write with `stop_following_host()`. | `physics/wind_field.gd:79-80, 233-239, 337`; `network/network_gameplay_bridge.gd:413` |
| B3 | **Rebind capture has two owners.** Mouse-clicking Cancel, or arming Reset, clears only the HUD's copy. The next key press (including Enter/Space on the focused button, or arrow keys) is bound and saved. Keyboard and pad users can't use Cancel at all, and the mouse wheel can be bound. | Traced by 3 agents; I re-read `:219` | One owner: the director holds `{IDLE, LISTENING, ERROR}` and the HUD emits a cancel signal and only renders. | `gameplay/input_director.gd:14,44-110`; `ui/input_remap_hud.gd:71,86-134,219,509` |
| B4 | **A completed Storm Orbit can bail on landing.** The signature branch returns early but never clears the `spin_degrees`/`flip_degrees` accumulated before it. A 90° pre-spin gives "Under-rotated spin" and loses 2400 points. | Traced; I re-read | Zero spin/flip on signature commit, or skip `_landing_safety` when the signature is complete. Also clear `entry_note` in `reset`/`bail`/`_clear_active_state`. | `player/trick_controller.gd:136-179, 224-260` |
| B5 | **The input bindings file has implicit sub-versions.** `pump` and `photo_mode` were added with no shim and no schema bump. Any pre-2026-10-05 file fails to load and silently resets to defaults, and the next edit makes the loss permanent. | Traced | Fill missing actions from project defaults (generalise the `toggle_camera` shim). Surface a failed load instead of saving over it. | `core/input_bindings.gd:243-304` |
| B6 | **A failed profile load is treated as fresh.** A newer-schema, corrupt or transiently unreadable profile is overwritten with defaults on the next autosave or on quit. `EquipmentCondition` has the same pattern. | Traced | Record the load outcome `{Fresh, Loaded, Rejected}`. In Rejected, move the file aside before the first save. | `core/player_profile.gd:102-151, 289`; `gameplay/profile_director.gd:45-51, 252`; `world/equipment_condition.gd` |
| B7 | **Boost has no "empty" lockout.** Held at zero charge it toggles on every other tick: about 240 N average, the budget overspent ~2×, and the VFX flickers. | Traced | An exhausted latch, or a minimum charge to start boosting. | `physics/sailing_dynamics.gd:337-353` |
| B8 | **The rig-contact overload latch survives a wipeout.** `overload_seconds`/`fall_requested` are cleared only on respawn, so the first ticks after climbing aboard can re-trigger a fall. | Traced (the effect is suspected) | Zero both on `begin_wipeout` or the recovery restart. | `physics/rig_body_contact.gd:13-14, 138-156` |
| B9 | **The recovery feedback ring freezes during the climb.** `_enter_phase("climbing")` starts a ring, but the climbing branch never updates it, so a static ring slides with the rider for 1.35 s. | Traced | Step the ring in every phase, or use a ring-mode enum `{HIDDEN, BURST, LOOP}`. | `player/recovery_feedback.gd:40-47, 205, 236-246` |
| B10 | **The wake streaks across the sea after a reset.** Nothing lifts the wake or clears the heading on teleport, so FoamTrail joins the pre-reset and spawn samples into one quad, and `_carve` sees a huge yaw rate. | Traced | Lift the wake and clear `_has_heading`/`_turn_rate` on `run_reset`. | `player/board_vfx.gd`; `player/foam_trail.gd` |
| B11 | **The free-hand spring compares points in two coordinate spaces.** `posed_hands` is in rider space and `hand_targets` in board space, so the settle never engages when the rider leans and the hand pops up to 0.1 m on regrip. | Traced | Transform `hand_targets` into rider space first. | `player/rider_presentation.gd:427-446` |
| B12 | **A playtest approval can't be cleared.** Clearing an Approve leaves `[x]` on disk and the re-parse auto-approves it again. | **Probe** | Read `ticked` only on first import; derive the box from the verdict after that. | `tools/playtest_studio/playtest_plan.gd:101-104, 186-191` |
| B13 | **Playtest Studio crashes with no open issues.** The Prev/Next buttons stay visible and dereference `plan == null`. | Traced | Hide the nav row with the task controls. | `tools/playtest_studio/playtest_studio.gd:74-94, 354-361` |
| B14 | **Maneuver probe cases leak wind shadows into each other.** The field clock is frozen at t=1200, so shadows never go stale. Up to 11 earlier riders' wakes affect later cases, so **ADR 0001's turn-matrix numbers may depend on case order.** Same pattern as the known shared-WindField test leak. | Traced (the effect is suspected) | `field.clear_shadow(sim.get_instance_id())` per case, or one field per case. Re-run the matrix. | `tools/maneuver_probe.gd:54-153` |
| B15 | **The camera's landing-shake handler is never connected,** so `camera_polish_test.gd:71-72` passes vacuously. | Traced | Connect it or delete it, and fix the test. | `player/spring_follow_camera.gd:207-218, 257` |
| B16 | **Music audition outlives the tuning panel.** `forced_clip` persists after F8 closes the panel, so the music ignores the game. | Traced | Clear it on close. | `ui/audio_tuning_panel.gd:39-60` |

---

## Part 3: Worth a look, lower priority

- **Style application lifecycle** (`styles/style_director.gd`, suspected; needs a visual check).
  - Nodes spawned late, such as remote riders, stay unstyled until the next full apply.
  - After any settings change, `RiderCustomization.apply_to_root(world_root)` probably dresses *remote riders and the ghost* in the local player's Rider Lab outfit.
- **Trick pose transition is stored twice** (stance torso vs presentation limbs).
  - On grind attach the stance shapes `"" → Grind` while the limbs shape `Sail Grab → Grind`, so the curves differ.
  - The board's shown pitch jumps from the water pitch to 0 at takeoff and back on landing (`rider_presentation.gd:563-585`).
  - Fix: have the stance own one declared pose transition and the presentation sample it.
- **Weather source mode** (`world/weather_director.gd`). OWN / HOST / FIXED precedence is re-coded in four places. FIXED+HOST drops the host snapshot; this is latent today. Fixed conditions are correct only because of call order in `activity_director.gd:222-223, 277-278`. Use a `Source` enum.
- **Animation Lab offscreen render has no busy state** (traced).
  - Trails, slider edits or a second Capture during the `await` corrupt the shared Replay.
  - Bundle metadata is read after the await, so the JSON can mismatch the PNG.
- **Harness "hooked" has two definitions:** `hooked_in` vs `harness_load >= 0.5`. That gives about 0.175 s windows where a rider can be catapulted after unhooking. Document or unify.
- **Settling aboard after recovery** exists only in the stance and has no timeout. It could stall if a grip stays out of reach (suspected).
- **Bot pilot modes.** `_hold_leg` is never reset, contradicting its doc comment. `unstick` clears little. Decisions run while frozen.
- **The course lap number never resets,** so a one-lap time trial reads "LAP 03" across rematches.
- **Warboard "duel active" is stored twice** (`_duel_runtime` and `_state.duel`). The guard is repeated six times.
- **The Gale Run `scores` field changes meaning by phase:** checkpoint count while active, milliseconds in results.
- **Server input presses survive elimination** and fire on the respawn tick.

## Part 4: Fine as-is, or document only

These were reviewed and are acceptable. Write them down if anything.
- Recovery phases: already table-like. Making `is_wiped_out` a getter would be a small cleanup.
- Pump stroke
- Hydrofoil breach/vent
- Planing latch hysteresis (once #2 fixes the grind case)
- Adaptive music clip choice
- Haptics timers
- Event toast
- Photo mode save/restore
- Playtest session funnel
- Audio tuning edit flow
- Sea and swell blends
- Simulated weather cycle
- WorldBuilder and PropBatcher build latches
- GrindRail
- Animation Lab playback controls
- Replay/SimClip
- Lent-board sentinel
- Silhouette canopy sentinel
- Stance ownership flags

## Coverage

Every non-test `.gd` was assigned to exactly one agent, and each agent listed the candidates it rejected. Pure data and stateless files had no state machines:
- material factories
- `course_definition`
- `catalog`s
- `wind_sample`
- `weather_contract`
- `time_of_day`
- `visual_profiles`
- `model_texture_*`

`tests/` were not audited, only cited.

**Scratch probes,** outside the repo:
- `wind_field` shift and host-follow: `/private/tmp/claude-501/-Users-kvams--t3-worktrees-windsurfer-game-t3-00be89a4/d030b17f-75a9-4349-a3fb-c01274e30e75/scratchpad/proj/`
- playtest plan: `/private/tmp/claude-501/-Users-kvams--t3-worktrees-windsurfer-game-t3-00be89a4/d030b17f-75a9-4349-a3fb-c01274e30e75/scratchpad/plan_probe.gd`
