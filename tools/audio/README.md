# Windfall audio generator

`generate_audio.py` renders the adaptive music stems and the surf bed with stock
Python from a fixed seed, then encodes them with FFmpeg's built-in Vorbis
encoder. FFmpeg is an authoring tool only; the game does not need it.

```bash
python3 tools/audio/generate_audio.py
```

It writes:

| File | Content |
| --- | --- |
| `godot/assets/audio/music/pad.ogg` | Chord pad, in every clip |
| `godot/assets/audio/music/bass.ogg` | Plucked bass, planing and combo |
| `godot/assets/audio/music/drums.ogg` | Kick, clap, and shaker, planing and combo |
| `godot/assets/audio/music/gust.ogg` | Airy swell and shimmer; its level follows the gust factor |
| `godot/assets/audio/music/lead.ogg` | Mallet melody with echo, combo only |
| `godot/assets/audio/ambience/surf.ogg` | 16-second breaker loop for positional surf |

Every music stem is 8 bars of 4/4 at 100 BPM (32 beats, 19.2 s), and notes and
filters wrap around the loop so the seam does not click. Godot's
`AudioStreamInteractive` reads tempo only from stream metadata, so each music
stem's `.ogg.import` sets `loop=true`, `bpm=100`, `beat_count=32` and
`bar_beats=4`; the surf bed sets `loop=true`. Keep those values in step with
`AdaptiveMusic.BPM`, `BAR_BEATS` and `BEAT_COUNT`. `adaptive_audio_test`
fails if a stem loses them.

To replace the placeholder score with composed music, export each stem as a
stereo Ogg Vorbis loop of the same length and tempo under the same name.

FFmpeg's built-in Vorbis encoder only writes stereo, so the surf bed's two
channels are identical; Godot plays it positionally either way.
