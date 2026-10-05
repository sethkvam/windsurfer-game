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

This is the agreed open-ocean swell prototype. Curling breakers, whitewater and
shore-depth interaction remain future work. Online and server-simulated bot
events use the existing Flat Water boundary; returning offline restores the
chosen condition. Fixed reefs and course structures can be submerged, and
sailing underneath a reef shelf can pin the board: see
[A29](../.scratch/architecture-review/issues/29-big-wave-reef-contact.md).
Use clear water for this prototype; `R` remains the immediate reset.

## Verification

Verified on Godot **4.7.2**, Compatibility rendering, Apple M3 Pro. These are
automated and agent-observed native results; owner feedback on readability and
handling is still needed. The climbing trial uses 5 m/s wind; the other sailing
trials use 11 m/s wind, all in Balanced realism.

| Check | Evidence |
| --- | --- |
| Sampler, derivatives, transitions, flat lock, saved selection | `big_wave_test.gd` passed in 0.61 s; finite-difference error 0.000293; 5 simulated minutes of support, maximum resting clearance 0.176 m |
| Slower climb | 20 s, 57.7 m travelled, 21.8° pitch; clearance −0.095 to +0.136 m; no airborne or recovery ticks |
| Descending / across the face | 20 s each, no airborne or recovery ticks; maximum clearance 0.215 / 0.357 m; heel reaches 31° |
| Fast head-on crest launch | Five returns to water contact; maximum separation 6.12 m; deepest landing immersion 0.617 m |
| Recovery and transitions | Automatic recovery completed, returned to Reduced motion First Person; maximum transition clearance 0.150 m |
| Native replay | Four riding lines, recovery, reset, camera clearance, and bot-event flat-water fallback passed in 23.24 s |
| GPU geometry | All four sea conditions, translated water tile, three times including 3,600 s; maximum error 0.0558 m for Big Wave Sets, including 8-bit readback and mesh interpolation |
| Native appearance | Chase, recovery / First Person, and all three art styles inspected; before/after captures use the same location and phase |
| Full regression | 63 scripts, six rig-input replay cases and main-scene smoke passed in 115.01 s; no script-load or assertion failures |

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
  --script res://tests/big_wave_runtime_test.gd -- --capture

# Same-location Rolling Swell / Big Wave Sets comparison, including all styles.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-big-wave-comparison.log \
  --script res://tests/big_wave_runtime_test.gd -- --capture --comparison-only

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
  the saved sea choice. Confirm online/bot events display Flat Water and leaving
  them restores the offline choice.

Evaluate these before expanding the story into breaking surf.
