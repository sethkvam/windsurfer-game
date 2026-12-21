# Windfall — Godot vertical slice

This is the native Godot interpretation of Windfall. It combines the deeper 60 Hz sailing playground with an explicit host-authoritative multiplayer layer, combat, bots, Gale Run, Storm Crown, and Warboard while retaining runtime-selectable art and realism.

Physics, collisions, water, wind cues, interface, and audio remain authored in code. Race courses are data: each is a `CourseDefinition` resource in `gameplay/courses/` listing its ordered gates, their headings and trigger size, and its route buoys, and its id keys personal bests and the saved ghost. A small checked-in Blender/GLB set now supplies the hero windsurfer, beacon, gates, buoys, and reef rocks; each has a procedural Godot fallback, and Blender is not required to run the game. The freeride board uses a sculpted rocker and rails, segmented EVA traction, mast-track hardware, swept carbon fin, rail paint, deck graphics, and physically differentiated PBR finishes without changing the authoritative collision. Solo play requires no account or network service; native multiplayer is an explicit direct host/join action.

## Run it

The project was validated with Godot 4.7.2. From the repository root:

```bash
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot
```

Or import `godot/project.godot` in the Godot project manager and press **F6**/**Run Project**.

Windfall opens at an activity selector. Freeride and Windward Circuit run locally; Gale Run, Storm Crown, and Warboard can run against a local Squall bot or through explicit direct multiplayer. Every activity follows selection, countdown, play, results, and rematch-or-exit under one lifecycle owner, and only the chosen activity's rules and HUD are enabled.

In **Windward Circuit**, follow the cyan beacon through all seven gates in order. Gate 1 starts the clock, gate 7 completes the lap, and the results screen reports the session best. Freeride rewards ramps and rails: attempted trick score stays pending until a clean water landing, while a bail loses the unbanked points. A rail is part of the air: a trick carried onto a rail and each clean grind stay pending through the next air and bank together on the water landing. Reaching a rail mid-rotation saves an under-rotated trick instead of bailing; that rotation just scores nothing.

The first ride now opens with an interactive tutorial driven by actual gameplay observations rather than a countdown. It guides acceleration, sail trim, carving, a completed tack, automatic wipeout recovery, a course gate, and a clean basic trick. The card adapts its controls to keyboard/mouse or controller input and its tack guidance to the active sailing-realism setting. Technique detail is optional; the tutorial can be skipped, restarted, or replayed from Settings at any time.

**Progress and challenges** on the activity selector shows the saved Windward Circuit best, highest freestyle score, and three explicit challenges. Completing three laps, earning 1,500 freestyle points, and recovering three times unlocks selected existing Rider Lab cosmetics. The schema-v1 profile stays in `user://player_profile.json`, uses atomic replacement plus backup recovery (an unreadable or newer profile is first copied to `player_profile.json.rejected`), contains no account or cloud data, and can be deliberately reset from the progress screen.

**Record a first-session playtest locally** starts the tutorial and an anonymous
milestone recorder. It captures first-success times for acceleration, a tack,
recovery, a gate, an event finish, and a trick, then saves on completion or
explicit end. See [docs/FIRST_SESSION_PLAYTEST.md](docs/FIRST_SESSION_PLAYTEST.md)
before using those reports to change handling.

Controls:

| Input | Action |
| --- | --- |
| A / D or left / right | Pivot the board underfoot left / right; water, momentum, and sail load determine the resulting turn. In the air, spin; while grinding, correct balance |
| W / S or up / down | W pushes the sail away from the rider; S pulls it toward the rider. Wind strength and angle determine the resulting drive. In the air, flip |
| Q / E | Hold a left- or right-side grab while airborne |
| F | Perform the original full-flow signature move when the Flow meter is ready |
| Space | Jump; press again while grinding to pop off the rail |
| Shift | Boost while charge remains |
| P | Pump the sail: hold to reach the rig out, release to pull. Repeat to get onto the plane in light wind |
| C | Pause and open the Rider Lab for outfit, helmet, skin tone, board livery, and sail livery |
| R | Immediately reset to the launch point (optional recovery shortcut) |
| V | Change view: Chase, First Person, then Quarter. First person keeps a stable horizon and shows the board, sail, and hands; Quarter sits low on the aft quarter the rider stands on |
| Right mouse drag, or , / . | Orbit the Chase or Quarter camera round the rider. It stays where you leave it until you recentre or change view |
| / or middle mouse | Recentre the camera |
| Escape | Pause and open settings |
| H | Photo mode (offline only): pause, hide the HUD and orbit a free camera (mouse drag, A/D, W/S; wheel or Q/E zoom). Space saves `user://screenshots/windfall-<timestamp>.png`; H or Escape returns |
| 1 | Cycle art direction |
| 2 | Cycle graphics quality |
| 3 | Cycle sailing realism |
| Left mouse | Fire the selected weapon outside the sanctuary; fire during a Warboard action duel |
| Tab | Cycle weapon |
| X | Reload |
| F8 | Playtest sound-mapping panel: audition, remap, and level every sound live |
| F1 | Send Claude or Codex a note about the frame on screen (runs from source only; see [the feedback chat guide](../docs/feedback-chat.md)) |

The default gamepad layout uses the left stick to pivot the board and the right
stick up/down to push the sail away or pull it toward the rider,
A to jump/pop, LT to boost, left-stick click to pump, LB/RB for grabs, X for the
signature trick, Y to reset, RT to fire, right-stick click to change view,
right stick left/right to orbit the camera, D-pad left to recentre it,
Start for Settings, Back for Rider Lab, and D-pad right for photo mode.
While weapons are live, as in Gale Run, Storm Crown and online free sailing
(not during a countdown or results), X reloads and Y cycles weapons: a press that also
fires a combat action counts only as that action, so it neither fires the
signature nor resets the board. Keyboard F and R, and a remap that gives either
action its own button, still work there. D-pad/left-stick navigation,
A accept, and B cancel cover the activity selector, settings, connection setup,
progress, controls, and Warboard. Tutorial and HUD control labels follow the
most recently used device. A control strip along the bottom of the view lists
the controls live in the activity besides sail and steering: pump, jump and
boost everywhere, the grabs and signature in Freeride, and the weapon actions
while weapons are live. Settings → **Control strip** chooses Fading (each
control dims once used and the strip fades when all are used or after 25
seconds, returning after a pause or a change of device), Always shown or
Hidden.

Settings → **Sea condition** offers Flat Water, Gentle Chop, **Rolling Swell**,
and **Big Wave Sets**. Big Wave Sets adds long, grouped swells with bright crest
cues and physical faces; allow 12 seconds for the sets to build. Use open water,
choose a line across the face, and ease the sail before a fast head-on crest.
Long swells shoal to calm water near islands and the boundary reef. See
[Big Wave Sets](../docs/big-wave-sets.md) for controls and verification.
Rolling Swell is the default for new profiles; existing saved sea choices remain
available. Shared traveling waves drive the rendered ocean, buoyancy, downhill
wave-face acceleration, and water-relative drag. The wake follows that same sea.
Settings → **View** also selects Chase, First Person or Quarter, and the
choice persists locally. Quarter follows the rider to the other side of the
board after a tack or gybe, crossing behind the board. First person's
recovery temporarily uses chase view, then restores the selected view. Reduced
motion steadies first person and removes impact shake. See the
[water overhaul evidence](../docs/water-overhaul.md) for captures and
measurements. Online, everyone sails the host's sea condition.

Open **Remap controls and analog dead zones** from Settings to replace any
curated keyboard, mouse, gamepad-button, stick, or trigger binding, tune paired
steering and sail-stick dead zones, or restore the checked-in defaults. A
remap replaces only that device's slot, so keyboard/mouse remains available
when controller input changes and vice versa. Overrides are stored locally in
schema-v1 `user://input_bindings.json`. A file from before an action existed
keeps its remaps and gives the new action its defaults. Invalid or newer files
recover to project defaults and are first copied to
`input_bindings.json.rejected`.

There is no separate maneuver button. To tack, build a little speed on a close-hauled course, hold A or D to pivot into the wind, press W to push the sail away as the bow crosses the wind, then press S to pull it back toward you on the new tack. Wipeouts come from the rider's balance. The rider hangs back against the sail's pull and can ride heavily sloped; steady overpowering only deepens the lean. Losing pull suddenly while hanging deep (a lull, or snapping the sail away) or letting the board fall off onto the new tack with the sail still held on the old side drops the rider backward past 80 degrees, and a big gust hitting an upright rider pulls them over the boom. A rig swung hard into a rider who has no foot planted, or held against them, also knocks them off. Recovery continues automatically: the rider falls, treads water, climbs back aboard, and returns sailing-ready at the same spot. Press R only when you want the optional immediate reset to the launch point. Accessible sailing gives the rider more strength to recover their balance than Simulation. To gybe, start on a broad reach and keep pivoting through dead downwind while pushing the sail away for the boom hand-over. The HUD reports port/starboard tack and shows `tacking`, `gybing`, or the current recovery phase during the transfer.

## Native multiplayer, combat, and modes

The project starts completely offline. Choose an activity first. For an activity that supports multiplayer, select **Multiplayer** to open its connection setup, then choose one of these explicit paths:

1. On the host, enter a rider name, color, room, and port (default `8910`), then choose **Host**.
2. On another running Godot copy, enter the host address, the same port and room, then choose **Join**. Use `127.0.0.1` for a second copy on the same Mac or the host's LAN/VPN address from another device.
3. Use **Go offline** to close the owned listener/connection and return to activity selection.

The host is peer 1 and steps the room on every 60 Hz physics tick. Clients send bounded input at 30 Hz, plus actions; the host owns remote transforms, weapon validation, ammunition, cooldowns, projectiles, damage, pickups, elimination, three-second respawns, scores, race progress, Storm Crown hazards, and every Warboard move and duel. Schema-v1 snapshots replicate at 20 Hz. Remote riders interpolate authored presentation without creating cameras, audio players, or authoritative collision. A Squall bot keeps a one-human host playable and yields its room slot when another human joins; Warboard also seats a deterministic bot when only one human is available, and a human who joins later takes that bot's seat, even mid-match.

Combat is quiet inside the 52-meter sanctuary. Sail outside it before using the Zephyr Rifle; weapon pickups in the world unlock Coral Scatter and Gale Orb ammunition. Health, ammunition, selected weapon, mode phase, and the authoritative score appear in the multiplayer HUD.

Activities are discovered and started from the activity selector; the connection panel contains only host/join configuration:

- **Gale Run** uses the native seven-gate route with a shared countdown, ordered checkpoint enforcement, missed-gate penalties, session bests, and host-owned finish results.
- **Storm Crown** scores riders in a moving 34-meter zone for 45 seconds and applies deterministic gust and wave impacts from the host, each announced in the combat HUD about a second before it hits.
- **Warboard** is a complete 5×5 tactical match. Select a piece and destination in the board panel; legal captures enter a replicated action duel using A/D and W/S to dodge and left mouse to fire; the host aims every shot at the opponent. Crown elimination ends the match.

This is direct Godot-to-Godot WebSocket multiplayer. There is no matchmaking, relay, NAT traversal, account service, or automatic TLS certificate provisioning. Internet play therefore requires a deliberately configured reachable host, such as an approved VPN or port-forwarding setup; do not expose an untrusted listener casually.

For freestyle play, approach a ramp or raised rail with speed. Spins, flips, Sail Grab (Q), Fin Reach (E), and Rig Transfer (Q+E) can be combined in one air. Repeating the exact same named trick earns progressively less, encouraging varied lines. The Flow meter grows through clean landings and rail control; full Flow unlocks the original Storm Orbit signature and a bounded boost reward. Rail balance is readable in the HUD and corrected with A/D. Space deliberately exits a rail, making transfers and clean landings player-controlled. Four routes provide a difficulty ramp: Harbor Primer, the two-piece West Launch Relay, the rising Crosswind Kink, and the expert Stormhook Traverse. Customization in the Rider Lab is presentation-only: it updates the real rider/equipment materials live while leaving wind, collision, balance, speed, and scoring unchanged.

**Named moves.** Spins and flips earn real names, and more points, when they start the way the real move does (`TrickController.NAMED_MOVES`). A **Forward Loop** (S flips forward) needs a crest, ramp or rising wave face at 9 m/s or more; two make a **Double Forward Loop**. A **Backloop** (W) needs 6 m/s. A **Vulcan** is a half spin downwind (away from the wind) popped with Space from the plane on a reach; a full one is a **Spock**. A half downwind spin off the wind is an **Air Jibe**, and a Fin Reach held through big air at speed is a **Table Top**. The same rotation from the wrong entry scores as a plain spin or flip, and the trick card says what the named move needed.

The focused HUD leads with the current objective, event progress, board speed,
sail trim, point of sail, maneuver/recovery state, and the player-up wind
control map. The side map combines live true/apparent wind arrows, current sail
pose, a gold drive/turn tendency, and remap-aware W/S/A/D key badges so the
player can see the full `input -> wind load -> result` chain. A striped
windsock above the masthead follows apparent wind (the shared local wind minus
board velocity), matching the airflow on the sail. It hangs when that airflow
is calm and extends as it strengthens. World streaks and the cyan compass
arrow show true wind; the magenta arrow and moving masthead sock show apparent wind. Settings can
enable **Instrumented HUD** to add true/apparent wind,
drive force, heel, and planing diagnostics; that preference persists locally.
The player publishes raw simulation facts through
`GameEvents.publish_telemetry`; that event seam normalizes one schema-v1
observation, derives point of sail and weather activity once, and supplies the
same detached snapshot to the HUD, audio, and weather-condition runtime. A
dedicated freestyle card distinguishes pending score from banked total, exposes
combo and Flow, and adds a balance meter only while grinding. The rider's
forward POV stays fixed at the top while the map, cardinals, and wind arrows
rotate underneath it. World streak length, travel, brightness, and pulse follow
the locally sampled wind; calm samples show no arrows or streaks rather than
inventing a fallback direction. A seven-gate loop, two launch ramps, reef
boundary, four islands, and a detailed windward beacon make the 350-meter arena
easy to read. A world-space foam trail and GPU spray scale with speed, planing,
boost, and airborne state. The sail canopy visualizes live apparent-wind
pressure, gust strength, and sheet tension without feeding back into physics.
Wipeouts add dedicated water-entry, treading, and reboard effects plus
synthesized audio; tricks, rail locks, and clean freestyle landings have cached
procedural cues and bounded chase-camera emphasis.

Music is a layered score on Godot's `AudioStreamInteractive`. Its drift,
planing, and combo clips share one 100 BPM song position: getting on the plane
brings in bass and drums on the next beat, a landed combo of two or more
moves adds the lead for 12 seconds, and a wipeout settles back to drift on the
next bar. The gust stem swells with the live gust factor. Positional ambience
plays surf from the nearest stretch of each island shore and of the boundary
reef, seabird calls over the islands, and a rig whistle whose volume and pitch
rise with apparent wind. Press **F8** for the playtest sound-mapping panel:
audition each event, remap its cue, tune its volume and pitch, and set music
stem and ambience levels while you sail. **Save** writes
`user://audio_tuning.json`, which later launches load; **Copy JSON** exports the
mapping for `audio/audio_tuning.gd`'s defaults. The stems and surf bed are
generated by `tools/audio/generate_audio.py`.

`InputBindings` supplies the same live binding labels to Controls and gameplay prompts. Controls lists every binding in runtime order; the tutorial and control map use the first binding for the active device. InputMap remains authoritative through remapping, loading and reset.

## Weather, wind, and sailing model

The active weather snapshot is the authoritative macro wind regime. It supplies bounded wind speed, meteorological `FROM` direction, gust strength and period, direction variation, and turbulence. `WindField.set_weather(snapshot)` moves toward that regime smoothly so a provider update cannot create an instantaneous force impulse. `WindField.sample_at(position, time)` remains the single source for sailing forces, visible wind streaks, and the masthead windsock. It combines the current regime with height shear, a travelling periodic gust band, gust veer, and bounded low-frequency Fourier turbulence. Gust phase integrates frequency through weather changes, so changing the gust period cannot accelerate the oscillation with session age. The field owns the runtime clock used by the board and world streaks, including after time spent in activity selection. The field is analytic and deterministic, so identical fixed-time samples and fixed-step simulations remain reproducible.

Races sail **wind shifts**: `WindField.set_shift_pattern` swings the direction slowly back and forth (Oscillating, Slow swings, Shifty, or a persistent Veering or Backing trend with swings about it) from each countdown. Course time trials and Gale Run sail Oscillating, each day's Daily its own pattern, and Freeride and Skill trials a steady direction. The compass marks the mean wind with a white diamond and draws the swing as a green (lift) or orange (header) arc, and the panel below it suggests the tactic: tack on a header upwind, gybe on a lift downwind.

**Gear.** Settings → Sail size picks 4.7, 6.2 or 7.8 m², and Settings → Board picks a Freeride, Slalom, Wave or Freestyle board (`physics/board_types.gd`). A rider can only hold so much pull: past `SailingDynamics.RIDER_HOLDABLE_MOMENT_NM` they ease the sail, give up drive to flogging drag and lose some balance, so on a beam reach the 7.8 is fastest below about 11 m/s, the 6.2 around 14 m/s and the 4.7 from 16 m/s (measured crossovers in `Kit.SAIL_FASTEST_FROM_MPS`). The slalom board planes earliest and is fastest flat out and upwind but turns widest and pops lowest; the wave board carves tightest; the freestyle board pops highest and spins fastest but is slowest. The freeride sits between them. Both choices travel with network input so the host sails them.

**Freeride wind.** The Freeride card and Settings → Freeride wind choose **Light** (17–20 kn, suits the 7.8), **Steady** (24–27 kn, the 6.2), **Strong** (34–40 kn, the 4.7) or **Changing weather**, the default simulated cycle (`gameplay/freeride_wind.gd`). A fixed strength pins wind, gusts and sky through `WeatherDirector.start_fixed_weather` from the countdown, on the player's own sea; a change during play eases in through `WindField.set_weather`. A room's clients sail the host's choice with its weather. Trials, courses, the Daily Circuit and matches keep their own wind.

**Hydrofoil.** The fifth board flies on a wing (`physics/hydrofoil.gd`). From about 4 m/s board speed the wing lifts the hull clear of the water; flying, only the foil drags, so it makes 9–11 m/s in 6 m/s of wind where no hull planes. Ride height is the rider's: Q (back foot) lifts the nose, E (front foot) presses it down, and the tail wing only slowly trims out a gust. Past 0.72 m the wing breaches, ventilates and drops the board, which crashes at speed. Accessible holds a 0.42 m cruise for you, Balanced helps, Simulation leaves it to you. The telemetry panel shows RIDE HEIGHT, the control panel coaches it, and the **Fly the foil** Skill trial asks for 15 s of flight in gusty 8 m/s.

**Harness lines.** Settled on the plane with both hands on a drawing sail, the rider hooks into the harness (a clack, and the telemetry panel's HARNESS row). Hooked in they hold the sail's full power, hang deeper on bent arms, and the lines run taut from the boom to the harness; unhooked they hold 75 % of it. They unhook to tack, gybe, pump or jump, off the plane and in a lull. Hooked in, a gust is harder to escape: easing the sail is slower, and an overload the rider cannot spill carries them over the boom, so an overpowered sail catapults more.

**Sail trim.** The telemetry panel shows the sheet as a bar: a marker at the sheet angle over a green band of the angles that keep flow attached in the current apparent wind. The band is centred on the angle trim assistance steers to (`RiderSim.trim_target_rad`), the same in every realism mode, and moves outward as you bear away. The label reads `IN TRIM` in the band and otherwise names the correction with its binding, such as `SAIL OUT · W` for a stalled sail. Two yellow telltales on the sail window of the rider you sail show the same judgement (`SailTrim.classify`): streaming flat in trim, lifting and fluttering when the sail luffs, drooping when it stalls and hanging in calm air. In calm air, in the air, through a change of sides and during recovery the bar shows no band.

Every sail casts a **wind shadow**. Each rider publishes its sail through `WindField.cast_shadow` every tick it is up, and `sample_at(position, time, exclude_caster)` slows the air in other sails' wakes: about 29 % right behind a 6.2 m² sail, 19 % two board lengths back, fading out over 34 m along the caster's apparent wind, with some sideways flutter. The ocean shows each wake as a pale, smoother slick, and the wind line turns amber with "DIRTY AIR −N%". Bots tack on headers and out of dirty air; one in three ignores both. Online, the host's `world` carries the shift pattern and each snapshot rider whether its sail is up, so clients feel the same shifts and wakes (protocol 9).

`SailingDynamics.resolve_true_wind(sample)` resolves each sampled wind before `RiderSim` fills reusable typed `SailingDynamics.StepInput` and `SailingDynamics.StepOutput` instances and calls `SailingDynamics.step(input, output)` once per physics tick. The in-process module follows one deterministic order: apparent wind and sail/board forces, rider and board moments, boost gating and charge, capped horizontal velocity, then water or airborne heel/roll/yaw integration. Its implementation hides the force equations and handling thresholds while returning the complete next horizontal and attitude state plus diagnostics.

`RiderSim` is the headless rider: it owns sail trim, maneuver and recovery policy, vertical motion, jumps and grinding, and applies the returned horizontal velocity, boost state, heel, rates, and yaw delta during the physics tick. `WindSurfer` is its scene-tree adapter: it reads Godot `Input` into a `RiderIntent`, is the `CharacterBody3D` the sim moves, coordinates presentation, and publishes telemetry. Engine and gameplay lifecycle knowledge stay outside the sailing module's seam.

`RiderStance` (owned by `RiderSim`) holds `RigBodyContact`, which resolves the supported rider and rig before sail forces are evaluated. The accepted rig angle drives both the force model and the visible sail. Contact loads enter `SailingDynamics` roll; excessive loads request the existing fall/recovery lifecycle. `RiderStance` solves reachable foot and hand contacts once per physics tick; `RiderPresentation` draws that solution on the authored joints, alongside sail, windsock and recovery effects. See [rig/body contact](../docs/rig-body-contact.md) for the collision model and evidence.

The 60 Hz sailing loop uses:

- locally sampled true wind and apparent wind (`true wind - board velocity`);
- dynamic pressure, projected sail area, angle of attack, lift and drag coefficient curves, and post-stall loss;
- a credible upwind no-go zone rather than omnidirectional acceleration;
- sail force applied through the rig's center of effort, producing drive plus roll and yaw moments;
- longitudinal board drag plus fin/lateral resistance and leeway, including a resisting yaw moment;
- reduced wetted area through the planing transition;
- rider weight shift and righting moment opposed to sail heel, with bounded stability assistance according to realism mode;
- moment-driven heel and speed-dependent yaw, momentum-carrying tacks and gybes, progressive sail-side transfer, gravity, jumping, and landing;
- SI-oriented tuning: meters, seconds, kilograms, newtons, and pascals where practical.

In short, the force path is `weather -> true wind -> apparent wind -> sail lift/drag -> board and fin resistance -> rider righting and steering -> acceleration, heel, yaw, or overload`. Easing the sail reduces both useful drive and rig load; stronger wind raises dynamic pressure quadratically, so squalls demand earlier trim and weight response. Weather presentation and wind physics read the same sanitized snapshot, while `WindField` remains the sole spatial wind authority.

This is a gameplay simulation, not certified marine-engineering software. It intentionally caps extreme speed and retains a small amount of stability help in the default mode.

## Presentation and handling options

The settings keep three concerns independent:

- **Art direction:** Coastal Ink uses graphic outlines and the original warm/coral palette; Natural Realism uses restrained marine colors and rough PBR-like surfaces; Stormglass uses violet fog, emissive accents, and high cinematic contrast.
- **Graphics:** Performance, Balanced, and High change wind-streak counts, particle budgets, shadows, repeated-prop LOD ranges, and 3D multisample coverage without changing the wind field or course. High also opts into the 2048px sail condition mask and 1024px course/reef textures and uses 4x MSAA to keep fine board rails and hardware crisp. Performance and Balanced retain the smaller integrated-GPU pack.
- **Sailing realism:** Accessible adds strong trim/stability assistance and earlier trim help; Balanced is the default physically grounded handling; Simulation requires manual trim, retains minimal stability help, and enforces the no-go zone strictly.

Reduced motion lowers water displacement, shoreline flow, sail flutter,
wake/spray activity, animated wind density, camera FOV change, banking, and
impact impulses. Camera impact feedback can also be disabled independently,
master volume is adjustable, and Instrumented HUD reveals advanced telemetry
without changing physics. High readability enlarges interface text and
strengthens information backing. Coaching hints shows the light-wind pumping
hint and, in Freeride after the first ride, a prompt naming each named
freestyle move and its keys when the rider meets its entry (`MoveCoach` reads
`TrickController.entry_met`); a move stops prompting once the profile records
it landed. The ocean uses multi-scale directional
displacement, reconstructed normals, Fresnel response, crest foam, scene-depth
shoreline foam, and sun glint while retaining each profile's palette.

## Model textures and local weather

Each art direction has original Standard and High analytic texture packs for five atlases: `hero_board`, `hero_sail`, `hero_rider`, `course_trim`, and `reef`. Every atlas has `basecolor`, OpenGL tangent-space `normal`, packed `orm` (R ambient occlusion, G roughness, B metallic), `customization` (RGB primary/secondary/accent tint weights), and `condition` (RGB wetness/salt-and-dirt/abrasion susceptibility) maps. Standard uses 1024px hero atlases and 512px course/reef atlases; High doubles them to 2048px and 1024px. High is loaded only when selected, and any absent High map falls back independently to Standard before the authored material fallback. The game loads only maps a shader samples: course trim and reef use all but `condition`; of the hero atlases only the sail's `condition` mask is drawn. See `tools/blender/README.md` for deterministic rebuild commands and the complete channel contract.

Local weather is offline and deterministic by default, cycling through clear, overcast, rain, and squall snapshots from an explicit seed and supplied game time. Each sanitized snapshot drives both presentation and the target macro wind regime; the spatial `WindField` applies the transition and continues to generate coherent gusts and turbulence. New equipment starts exactly pristine; wetness, salt, sun fade, and abrasion then respond gradually to bounded weather and activity. Those four equipment-condition values are saved separately in `user://equipment_condition.json`; the local player profile stores settings, Rider Lab choices, records, challenges, and cosmetic unlocks. Neither save contains location, weather-source, account, network, or provider-specific data.

`WeatherDirector` is the weather authority module. `bind_runtime(wind_field, presentation_observer)` immediately replays one sanitized weather/condition pair, then preserves physical wind → presentation → passive observer order for every coalesced update. The offline simulation and plain-Node test stand-ins satisfy the same structural provider seam through `get_snapshot()` plus `weather_changed`; there is no shallow provider base class. A future real-world adapter must remain an explicit opt-in replacement and cannot make location or network access part of the default runtime. Regardless of adapter, sanitized wind values enter sailing only through `WindField`; weather cannot bypass it to mutate collision, controls, or scoring.

## Validate it

```bash
./godot/scripts/validate.sh
```

The validation script runs deterministic wind-regime transitions, sail/board/rider moment checks, cross-weather sailing integration, native protocol/transport trust checks, authoritative combat, Gale Run, Storm Crown, complete Warboard rules and duels, room integration, multiplayer UI/input seams, controller coverage/remapping/deadzone recovery, local profile/challenge recovery, force and recovery tests, freestyle scoring/flow and rail interaction, authored grind-course contracts, Rider Lab material isolation, ordered course timing, camera accessibility and impulse checks, recovery audiovisual feedback, Blender GLB import/hierarchy and board-quality checks, per-surface PBR styling, authored-player and VFX construction, world structure, style/quality independence, the fully composed scene smoke test, and a short main-scene runtime.

Run the full script in agent sandboxes with their writable `TMPDIR` preserved.
Validation logs, rig replays, and Animation Lab's temporary resources and capture
bundles use that directory. Tests and capture scripts share `tests/test_temp.gd`,
which falls back to `/tmp` when `TMPDIR` is empty or unset.

Validation first checks that every tracked `.gd` script has a tracked `.gd.uid`
companion. After importing a new script, add both files to Git before validating.

### Writing tests

- **Add a suite test by extending the base.** Start the script with `extends "res://tests/test_case.gd"` and put it in `tests/`; `tests/run_tests.gd` discovers it, so no list needs editing. Write it as before: `_initialize()` starts it, `root`, `process_frame`, `physics_frame` and `paused` reach the shared tree, print a `PASS` line and finish with `quit(code)`.
- **Run one or a few tests through the runner.** `godot --headless --audio-driver Dummy --path godot --script res://tests/run_tests.gd -- planing_feedback_test rider_sim_test`. Suite tests extend the shared base and need the runner's tree and lifecycle; launch them through `run_tests.gd`. Options starting with `-` pass through to the tests (`-- big_wave_runtime_test --capture`). `validate.sh` adds `--fixed-fps 60`, which keeps 1/60 s frames but drops real-time pacing.
- **The suite shares one process.** Between tests the runner frees whatever the test added to the root, unpauses the tree, and restores `GameSettings`, the input map and the `Engine` time and physics rates. A test that changes other global state must restore it. A script that genuinely needs its own process (rendering through a real display, or a tool with its own command line such as `trick_trial.gd`) keeps `extends SceneTree`; a `*_test.gd` of that kind goes in `STANDALONE` in `run_tests.gd`, and one `validate.sh` should run goes in its `standalone_tests` list.
- **`validate.sh` splits the suite across workers.** Up to four Godot processes (one per CPU; `WINDFALL_TEST_WORKERS=1` for a single process) claim tests from a shared directory, so the suite takes about as long as its slowest test. Every process shares one `user://`, so tests whose source names the main scene or a class that saves there run only in worker 1, one after another; `USER_DATA_PATTERN` in `run_tests.gd` lists those names. A new class that saves to `user://` belongs in that pattern.
- **Keep disposable probes in `godot/.godot/`.** Run a standalone `SceneTree` probe with `godot --headless --path godot --script res://.godot/<probe>.gd`. That directory is ignored by Git, and probes stay outside the suite's discovery directory. Put a probe worth keeping in `tests/` as a suite test and commit its generated `.uid`.

### Cropping playtest captures

For a centered crop on macOS, use `sips -c <height> <width> <input.png> --out <output.png>`.
For a crop at a specific position, use
`ffmpeg -i <input.png> -vf crop=<width>:<height>:<x>:<y> -frames:v 1 <output.png>`.
These tools cover capture cropping without a Pillow dependency. Check the tool's
result in the active sandbox; permissions can differ between agent providers.

### Writing rider tests

- **Drive riders through `RiderIntent`.** Set `reads_local_input = false` and fill `surfer.intent` before each tick. A scripted `Input.action_press` inside a physics tick reports `just_pressed` on the following tick, so input-driven replays land one-shot presses a tick late; `rider_intent_test` presses one tick early when it compares the two paths.
- **Advance a `WindSurfer`'s pose with the sim.** Call `surfer.sim._advance_stance(...)` or `surfer.sim.stance.advance(frame, delta)`. A bound `presentation.advance` only redraws; a standalone `RiderPresentation` still owns and solves its own stance.
- **Edit the body, not a copy.** `RiderSim` reads `body.global_transform` and `body.velocity` each tick, and `WindSurfer` is that body, so setting `surfer.global_position` or `surfer.velocity` between ticks takes effect. Keep transform state on the body rather than caching it in the sim.
- **Keep forwarding properties assignable and typed.** `WindSurfer` exposes rider state such as `contact`, `rig_contact` and `heel_angle` as properties that forward to `sim`. Each needs a setter (tests swap them) and its script type (callers rely on `:=` inference).
- **Import after adding a `class_name`.** Run `godot --headless --path godot --import` so the class cache and `.uid` files update before running a new script; CI does the same.
- **Record a baseline before refactoring rider code.** Log a full-precision trace (`var_to_str` of transform, velocity, trim and the event sequence) for a scripted ride, then diff it after the change.

## Layout

- `core/` — shared units, settings, and event seams.
- `physics/` — deterministic wind and sail/board force models.
- `assets/models/` — runtime Blender GLBs plus deterministic manifests/import settings.
- `player/` — windsurfer and freestyle controllers, rider customization, authored/procedural visual fallback, reactive sail, wake/spray, and spring camera.
- `gameplay/` — local course/freestyle systems plus host-owned room, combat, Gale Run, Storm Crown, and Warboard authority.
- `network/` — bounded protocol, explicit native host/client lifecycle, local input intent, reconciliation, and remote-rider presentation.
- `world/` — deterministic arena/collisions, spatial MultiMesh prop batching/LOD, animated ocean, and wind visualization.
- `styles/` — three art profiles and quality application.
- `ui/` and `audio/` — telemetry/settings, synthesized cues, adaptive music, positional ambience, the playtest sound-mapping panel, and the feedback chat.
- `tests/` — headless deterministic and integration checks.

Blender generator scripts, audited MCP setup, and editable `.blend` sources live in the repository-level `tools/blender/` directory. See its README and `docs/BLENDER_GRAPHICS_ORCHESTRATION.md` for the reproducible asset contract and small-team execution prompt.

## Current boundary

The native game covers the multiplayer trust model, combat loop, solo bot support, Gale Run, Storm Crown, complete Warboard match, local profile progression, and remappable keyboard/mouse plus gamepad controls. The host uses the real Godot rider as local authority and runs the same headless rider simulation for every remote rider and bot, while clients predict with that simulation and reconcile to host snapshots. Direct-network operational hardening, matchmaking/relay services, WAN security, mobile/touch controls, and release certification remain outside this local vertical slice.


## Windsurfing realism playtest

The sail's loaded face now determines lift direction, including braking when
backwinded. Trim assistance aims for attached flow relative to apparent wind and
yields while W/S is held. Every realism mode uses the same physical wind;
assistance changes trim, balance and drag instead of changing the indicators' wind.
Planing requires forward speed, carries fin-induced drag, and raises the board
slightly through the buoyancy spring. Signed roll lowers the loaded rail and the
rider shifts toward windward. The board rests near the waterline instead of
half a metre above it.

The Blender rig puts the sail and boom aft of the mast and includes joint and
grip anchors. The rider bends arms and knees with feet planted and hands following
the boom, adjusting torso position to stay within limb reach. The fabric uses
shared subdivided vertices, force-signed camber and airflow-driven luffing;
feathering removes pressure, while calm air stops flutter. The cloth omits the
solid inverted-hull outline that obscured its back face.

See [the playtest report](../docs/windsurfing-realism.md) for measured before/after
results, native render captures, reproduction commands and remaining limits.
