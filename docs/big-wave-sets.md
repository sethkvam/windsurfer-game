# Big Wave Sets — A21 prototype

Choose **Freeride → Settings → Sea condition → Big Wave Sets**. Give the long
swells 12 seconds to build, then use the bright crest lines and darker leading
faces to choose a route through open water. `V` switches Chase / First Person;
`W` eases the sail, `S` sheets in, and `A` / `D` steer. The selection persists
across launches. Rolling Swell remains the default for new profiles.

## What the condition does

Three long waves (96, 120 and 170 metres) join the existing six-component sea.
The two strongest components combine into sets with approximately 74 seconds
between envelope peaks at a fixed position. Individual crests travel at roughly
12–16 m/s. The measured set relief ranges from 3.2 m in a lull to 11.9 m in the
strongest sampled set, with face slopes reaching about 28 degrees.

The same analytic height, gradient, clock and water velocity drive the ocean,
wake, four-point board support, downhill acceleration and water-relative drag.
The existing sailing system consumes the resulting board roll, water motion,
apparent wind and rider balance; fast head-on approaches can launch from a crest.
Recovery follows the moving sea. Chase view now maintains water clearance,
including its reset and recovery positions.

Long-swell amplitude transitions preserve height and velocity, including when
interrupted. The long swells fade over 12 seconds; ordinary sea changes retain
their two-second transition. Wave direction keeps the existing gradual response
to sustained weather. Crest caps follow the physical ridge, with darker shading
on its forward face. Art style, graphics quality and Reduced motion keep the
same physical sea. The ocean's culling bounds include the maximum displacement.

Near fixed obstacles the long swells shoal to calm water: their height fades
over the last 40 m before each island (starting 3 m beyond its waterline) and
inside the boundary reef (calm from 160 m radius). Rolling Swell continues
there, so water stays within the islands' and reef shelves' collision heights.
A trough cannot carry a board under a shelf and a crest cannot carry it over an
island. The fade and its exact gradient are part of the shared sampler, so
contact, wake and rendering agree. This resolves
[A29](../.scratch/architecture-review/issues/29-big-wave-reef-contact.md).

This is the agreed open-ocean swell prototype. Curling breakers and whitewater
remain future work. Course gates and the beacon are not shoaled and can still
be submerged by a set.

Big Wave Sets also work online and in bot events (A11). The host's sea
condition applies to everyone. Every host snapshot carries the host's wind and
sea state (clock, weather transition, sea transitions and weather snapshot).
Each client copies that state, so it samples the same wind, gusts and waves as
the host at the same simulation time. A joining client's clock jumps to the
host's; after that it slews at most 5 ms per snapshot, so it never runs
backward. While connected, the client's own sea choice and weather wait; going
offline restores them. Solo bot events run on the player's own sea.

## Verification

Verified on Godot **4.7.2**, Compatibility rendering, Apple M3 Pro. These are
automated and agent-observed native results; owner feedback on readability and
handling is still needed. The climbing trial uses 5 m/s wind; the other sailing
trials use 11 m/s wind, all in Balanced realism.

| Check | Evidence |
| --- | --- |
| Sampler, derivatives, transitions, client state import (A11), saved selection, shoaling | `big_wave_test.gd` passed in 0.93 s; finite-difference error 0.000268 including every shoaling band; exact Rolling Swell height at every island shore and the reef; arena-wide maximum slope 0.58; 5 simulated minutes of support, maximum resting clearance 0.176 m |
| Slower climb | 20 s, 57.7 m travelled, 21.8° pitch; clearance −0.095 to +0.136 m; no airborne or recovery ticks |
| Descending / across the face | 20 s each, no airborne or recovery ticks; maximum clearance 0.215 / 0.357 m; heel reaches 31° |
| Fast head-on crest launch | Six returns to water contact; maximum separation 5.32 m; deepest landing immersion 1.16 m, below −0.65 m for at most 4 ticks |
| Recovery and transitions | Automatic recovery completed, returned to Reduced motion First Person; maximum transition clearance 0.150 m |
| Islands and reef (A29) | Reef-pinning start and a line into Home Island both touch the obstacle and sail on; immersion peaks at 0.91 / 1.00 m and stays below −0.65 m for at most 16 ticks (both on landings). Without shoaling, the same replays pin the board 5.23 m under ReefShelf16 for 33 ticks and 2.74 m against Home Island for 42 |
| Native replay | Four riding lines, the two obstacle lines, recovery, reset, camera clearance, and the bot event keeping Big Wave Sets (A11; previously a Flat Water fallback) passed in 24.57 s (18.0 s headless) |
| Online sea and wind (A11) | `native_game_server_test`: a client fed one host snapshot through the wire encoding samples the host's wind and Big Wave Sets height with zero difference over 10 s, picks up a new host forecast in the next snapshot, and slews a 0.2 s clock lag by 5 ms. `wave_runtime_test`: in the main scene a client set to Flat Water renders and rides the host's Big Wave Sets and shows the host's weather; offline restores its own choice |
| GPU geometry | All four sea conditions, a translated water tile inside Home Island's shoaling band (half strength), three times including 3,600 s; maximum error 0.0568 m for Big Wave Sets, including 8-bit readback and mesh interpolation |
| Native appearance | Chase, recovery / First Person, and all three art styles inspected; before/after captures use the same location and phase |
| Full regression | 63 scripts, six rig-input replay cases and main-scene smoke passed in 120 s after the A29 change; no script-load or assertion failures |

Numeric receipts are in [playtests/big-waves](playtests/big-waves/). PNG captures
stay under `$TMPDIR/windfall-big-waves` (or `/tmp/windfall-big-waves`) and are
reproducible with the commands below. Full-suite results are recorded with the
numeric receipts.

## Reproduce

```sh
./godot/scripts/validate.sh

# Native main-scene sailing replay and PNG captures; add --realtime to watch.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-big-wave-native.log \
  --script res://tests/run_tests.gd -- big_wave_runtime_test --capture

# Same-location Rolling Swell / Big Wave Sets comparison, including all styles.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-big-wave-comparison.log \
  --script res://tests/run_tests.gd -- big_wave_runtime_test --capture --comparison-only

# Native GPU readback of the production wave displacement shader.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-big-wave-gpu.log \
  --script res://tests/wave_render_test.gd
```

The implementation uses the project's supported shader and geometry APIs;
references checked against the installed engine's major/minor version:
[Godot 4.7 spatial shaders](https://docs.godotengine.org/en/4.7/tutorials/shaders/shader_reference/spatial_shader.html)
and [geometry culling bounds](https://docs.godotengine.org/en/4.7/classes/class_geometryinstance3d.html#class-geometryinstance3d-property-extra-cull-margin).

## Owner playtest checklist

- Compare Rolling Swell with Big Wave Sets from the same clear-water location.
  Wait for both a lull and a stronger set; check that approaching crests give
  enough warning to choose a line.
- Try a slow climb, a diagonal line across the face, and a descending run.
  Ease the sail before taking a crest head-on at speed; assess launch/landing feel.
- Allow a wipeout to recover, then confirm steering and sail input work again.
  Check Chase, First Person, and Reduced motion during this sequence.
- Switch back to Flat Water and wait 12 seconds. Restart the game and confirm
  the saved sea choice. Start a bot event on Big Wave Sets and confirm the sets
  stay. Online, confirm the client sees the host's sea (shown in the
  connection status) and that leaving restores the client's own choice.

Evaluate these before expanding the story into breaking surf.
