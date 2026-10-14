#!/usr/bin/env python3
"""Render Windfall's adaptive music stems and surf bed as seamless Ogg loops.

Stock Python renders every stem from a fixed seed; ffmpeg's built-in Vorbis
encoder writes the Ogg files Godot imports. All five music stems share one
tempo and length so AudioStreamInteractive can switch between their mixes on
the beat at the same song position. Notes and filters wrap around the loop, so
release tails and filter state continue across the seam without a click.

    python3 tools/audio/generate_audio.py
"""

from __future__ import annotations

import argparse
import array
import math
import random
import shutil
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

RATE = 44100
# Keep in sync with AdaptiveMusic.BPM / BAR_BEATS / BEAT_COUNT.
BPM = 100.0
BAR_BEATS = 4
BARS = 8
BEAT_SECONDS = 60.0 / BPM
FRAMES = round(BARS * BAR_BEATS * BEAT_SECONDS * RATE)
SURF_SECONDS = 16.0
PEAK = 0.8

ROOT = Path(__file__).resolve().parents[2]
MUSIC_DIR = ROOT / "godot" / "assets" / "audio" / "music"
AMBIENCE_DIR = ROOT / "godot" / "assets" / "audio" / "ambience"

# D major, two bars per chord: Dmaj9, Bm7(11), Gmaj9, A6/9sus.
PAD_CHORDS = [
    [50, 57, 61, 64, 66],
    [54, 57, 59, 62, 64],
    [55, 59, 62, 66, 69],
    [57, 59, 64, 66, 69],
]
BASS_ROOTS = [38, 35, 43, 45]
# (beat, semitones above the root, length in beats), per bar.
BASS_PATTERNS = [
    [(0.0, 0, 0.75), (1.5, 0, 0.5), (2.5, 7, 0.5), (3.0, 12, 0.4), (3.5, 0, 0.4)],
    [(0.0, 0, 1.0), (1.5, 0, 0.5), (2.0, 7, 0.5), (3.0, 5, 0.5), (3.5, 7, 0.4)],
]
# (bar, beat, midi note, length in beats): a pentatonic call and answer.
LEAD = [
    (0, 0.0, 74, 0.5), (0, 0.5, 76, 0.5), (0, 1.0, 78, 1.0), (0, 2.5, 76, 0.5), (0, 3.0, 74, 1.0),
    (1, 0.5, 69, 0.5), (1, 1.0, 71, 0.5), (1, 1.5, 74, 1.5), (1, 3.5, 76, 0.5),
    (2, 0.0, 78, 0.75), (2, 0.75, 76, 0.75), (2, 1.5, 74, 0.5), (2, 2.0, 71, 1.0), (2, 3.0, 69, 0.5), (2, 3.5, 71, 0.5),
    (3, 0.0, 74, 2.0), (3, 2.5, 66, 0.5), (3, 3.0, 69, 1.0),
    (4, 0.0, 71, 0.5), (4, 0.5, 74, 0.5), (4, 1.0, 78, 0.5), (4, 1.5, 81, 1.5), (4, 3.0, 78, 0.5), (4, 3.5, 76, 0.5),
    (5, 0.0, 74, 1.0), (5, 1.0, 78, 0.5), (5, 1.5, 76, 1.0), (5, 3.0, 74, 1.0),
    (6, 0.0, 76, 0.5), (6, 0.5, 78, 0.5), (6, 1.0, 76, 0.5), (6, 1.5, 73, 0.5), (6, 2.0, 69, 1.0), (6, 3.0, 73, 0.5), (6, 3.5, 76, 0.5),
    (7, 0.0, 76, 2.0), (7, 2.5, 74, 0.5), (7, 3.0, 73, 0.5), (7, 3.5, 69, 0.5),
]


def hz(note: float) -> float:
    return 440.0 * 2.0 ** ((note - 69.0) / 12.0)


def beat_frame(bar: int, beat: float) -> int:
    return round((bar * BAR_BEATS + beat) * BEAT_SECONDS * RATE)


class Stem:
    """A stereo loop whose writes wrap from the end back to the start."""

    def __init__(self, frames: int) -> None:
        self.frames = frames
        self.left = array.array("d", bytes(8 * frames))
        self.right = array.array("d", bytes(8 * frames))

    def add(self, start: int, samples: list[float], gain: float, pan: float = 0.0) -> None:
        angle = (pan + 1.0) * math.pi / 4.0
        left_gain = gain * math.cos(angle)
        right_gain = gain * math.sin(angle)
        frames = self.frames
        for offset, value in enumerate(samples):
            index = (start + offset) % frames
            self.left[index] += value * left_gain
            self.right[index] += value * right_gain

    def add_stereo(self, start: int, left: list[float], right: list[float], gain: float) -> None:
        frames = self.frames
        for offset in range(len(left)):
            index = (start + offset) % frames
            self.left[index] += left[offset] * gain
            self.right[index] += right[offset] * gain


def circular_lowpass(samples: array.array, coefficient: float) -> array.array:
    """One-pole low-pass run twice around the loop so the seam state matches."""
    state = 0.0
    output = array.array("d", bytes(8 * len(samples)))
    for _ in range(2):
        for index, value in enumerate(samples):
            state += (value - state) * coefficient
            output[index] = state
    return output


def white_noise(rng: random.Random, frames: int) -> array.array:
    return array.array("d", (rng.uniform(-1.0, 1.0) for _ in range(frames)))


def render_pad(stem: Stem) -> None:
    chord_frames = beat_frame(2, 0.0)
    attack = 0.9 * RATE
    release = 1.6 * RATE
    length = chord_frames + int(release)
    for chord_index, chord in enumerate(PAD_CHORDS):
        start = chord_index * chord_frames
        for voice, note in enumerate(chord):
            left: list[float] = []
            right: list[float] = []
            left_hz = hz(note) * 2.0 ** (-5.0 / 1200.0)
            right_hz = hz(note) * 2.0 ** (5.0 / 1200.0)
            phase_left = voice * 0.7
            phase_right = voice * 1.3
            for frame in range(length):
                if frame < attack:
                    envelope = math.sin(0.5 * math.pi * frame / attack)
                elif frame < chord_frames:
                    envelope = 1.0
                else:
                    envelope = math.cos(0.5 * math.pi * min(1.0, (frame - chord_frames) / release))
                tremolo = 0.85 + 0.15 * math.sin(2.0 * math.pi * 0.22 * frame / RATE + voice)
                phase_left += 2.0 * math.pi * left_hz / RATE
                phase_right += 2.0 * math.pi * right_hz / RATE
                left.append(envelope * tremolo * (math.sin(phase_left) + 0.22 * math.sin(2.0 * phase_left) + 0.08 * math.sin(3.0 * phase_left)))
                right.append(envelope * tremolo * (math.sin(phase_right) + 0.22 * math.sin(2.0 * phase_right) + 0.08 * math.sin(3.0 * phase_right)))
            stem.add_stereo(start, left, right, 0.2)
    stem.left = circular_lowpass(stem.left, 0.18)
    stem.right = circular_lowpass(stem.right, 0.18)


def pluck(note: float, seconds: float, decay: float, drive: float) -> list[float]:
    frequency = hz(note)
    samples = []
    phase = 0.0
    for frame in range(int(seconds * RATE)):
        t = frame / RATE
        envelope = min(1.0, t / 0.004) * math.exp(-t / decay)
        phase += 2.0 * math.pi * frequency / RATE
        tone = math.sin(phase) + 0.35 * math.sin(2.0 * phase) + 0.12 * math.sin(3.0 * phase)
        samples.append(math.tanh(drive * tone) * envelope)
    return samples


def render_bass(stem: Stem) -> None:
    for bar in range(BARS):
        root = BASS_ROOTS[bar // 2]
        for beat, interval, length in BASS_PATTERNS[bar % 2]:
            note = pluck(root + interval, length * BEAT_SECONDS + 0.25, 0.24, 1.5)
            stem.add(beat_frame(bar, beat), note, 0.55)


def kick() -> list[float]:
    samples = []
    phase = 0.0
    for frame in range(int(0.42 * RATE)):
        t = frame / RATE
        frequency = 46.0 + 90.0 * math.exp(-t / 0.045)
        phase += 2.0 * math.pi * frequency / RATE
        samples.append(math.sin(phase) * math.exp(-t / 0.2) * min(1.0, t / 0.002))
    return samples


def noise_hit(rng: random.Random, seconds: float, decay: float, brightness: float, bursts: int = 1) -> list[float]:
    samples = []
    low = 0.0
    for frame in range(int(seconds * RATE)):
        t = frame / RATE
        raw = rng.uniform(-1.0, 1.0)
        low += (raw - low) * 0.18
        # Brightness blends from body (low-passed) toward a high-passed sizzle.
        value = low * (1.0 - brightness) + (raw - low) * brightness
        envelope = math.exp(-t / decay)
        if bursts > 1 and t < 0.03:
            envelope *= 0.55 + 0.45 * math.cos(2.0 * math.pi * t * bursts / 0.03)
        samples.append(value * envelope)
    return samples


def render_drums(stem: Stem, rng: random.Random) -> None:
    kick_samples = kick()
    for bar in range(BARS):
        for beat in (0.0, 2.0):
            stem.add(beat_frame(bar, beat), kick_samples, 0.95)
        if bar % 2 == 1:
            stem.add(beat_frame(bar, 3.5), kick_samples, 0.6)
        for beat in (1.0, 3.0):
            stem.add(beat_frame(bar, beat), noise_hit(rng, 0.3, 0.085, 0.55, bursts=3), 0.5, 0.08)
        for sixteenth in range(16):
            accent = (1.0, 0.35, 0.65, 0.4)[sixteenth % 4]
            pan = -0.35 if sixteenth % 2 == 0 else 0.35
            stem.add(beat_frame(bar, sixteenth * 0.25), noise_hit(rng, 0.09, 0.022, 0.92), 0.22 * accent, pan)


def render_gust(stem: Stem, rng: random.Random) -> None:
    # Airy noise swells toward each chord change, under a shimmering chord.
    noise_left = white_noise(rng, stem.frames)
    noise_right = white_noise(rng, stem.frames)
    chord_frames = beat_frame(2, 0.0)
    for noise, target in ((noise_left, stem.left), (noise_right, stem.right)):
        low = 0.0
        band = 0.0
        for _ in range(2):
            for index in range(stem.frames):
                swell = (index % chord_frames) / chord_frames
                cutoff = 0.015 + 0.09 * swell * swell
                low += (noise[index] - low) * cutoff
                band += (low - band) * 0.25
                target[index] = (low - band * 0.6) * (0.25 + 0.75 * swell * swell) * 1.8
    for chord_index, chord in enumerate(PAD_CHORDS):
        for voice, note in enumerate(chord[1:]):
            frequency = hz(note + 12)
            samples = []
            phase = 0.0
            for frame in range(chord_frames):
                t = frame / RATE
                envelope = math.sin(math.pi * frame / chord_frames) ** 2
                shimmer = 0.5 + 0.5 * math.sin(2.0 * math.pi * (3.0 + voice * 0.7) * t)
                phase += 2.0 * math.pi * frequency / RATE
                samples.append(math.sin(phase) * envelope * shimmer)
            stem.add(chord_index * chord_frames, samples, 0.07, -0.6 + 0.4 * voice)


def mallet(note: float) -> list[float]:
    frequency = hz(note)
    samples = []
    phase = 0.0
    for frame in range(int(1.1 * RATE)):
        t = frame / RATE
        phase += 2.0 * math.pi * frequency / RATE
        body = math.sin(phase) * math.exp(-t / 0.32)
        strike = 0.3 * math.sin(4.0 * phase) * math.exp(-t / 0.05)
        samples.append((body + strike) * min(1.0, t / 0.003))
    return samples


def render_lead(stem: Stem) -> None:
    echo_frames = round(0.75 * BEAT_SECONDS * RATE)
    for bar, beat, note, _length in LEAD:
        start = beat_frame(bar, beat)
        samples = mallet(note)
        stem.add(start, samples, 0.5, -0.15)
        # A dotted-eighth ping-pong echo widens the lead without a reverb.
        stem.add(start + echo_frames, samples, 0.2, 0.7)
        stem.add(start + 2 * echo_frames, samples, 0.09, -0.7)


def render_surf(rng: random.Random) -> Stem:
    """Mono surf: low rumble, a crash, and a receding hiss for each breaker."""
    frames = round(SURF_SECONDS * RATE)
    stem = Stem(frames)
    noise = white_noise(rng, frames)
    rumble = circular_lowpass(noise, 0.012)
    body = circular_lowpass(noise, 0.09)
    waves = [(0.3, 1.0), (5.2, 0.7), (9.4, 0.9), (13.3, 0.6)]
    for index in range(frames):
        t = index / RATE
        rumble_level = 0.25
        crash_level = 0.0
        hiss_level = 0.05
        for start, size in waves:
            # Distance from this breaker, wrapped so the last one spills over the seam.
            dt = (t - start) % SURF_SECONDS
            rumble_level += size * (math.exp(-((dt - 1.0) ** 2) / 0.6) if dt < 4.0 else 0.0)
            if dt < 3.5:
                crash_level += size * math.exp(-((dt - 1.3) ** 2) / 0.08)
                hiss_level += size * 0.6 * min(1.0, max(0.0, dt - 1.2) / 0.3) * math.exp(-max(0.0, dt - 1.5) / 1.1)
        high = noise[index] - body[index]
        value = rumble[index] * 6.0 * rumble_level + body[index] * 1.4 * crash_level + high * 0.5 * hiss_level
        stem.left[index] = value
        stem.right[index] = value
    return stem


def normalize(stem: Stem) -> None:
    peak = max(max(abs(v) for v in stem.left), max(abs(v) for v in stem.right), 1e-9)
    scale = PEAK / peak
    for index in range(stem.frames):
        stem.left[index] *= scale
        stem.right[index] *= scale


def write_wav(stem: Stem, path: Path) -> None:
    pcm = array.array("h", bytes(4 * stem.frames))
    for index in range(stem.frames):
        pcm[2 * index] = max(-32768, min(32767, round(stem.left[index] * 32767.0)))
        pcm[2 * index + 1] = max(-32768, min(32767, round(stem.right[index] * 32767.0)))
    if sys.byteorder != "little":
        pcm.byteswap()
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(2)
        handle.setsampwidth(2)
        handle.setframerate(RATE)
        handle.writeframes(pcm.tobytes())


def encode(ffmpeg: str, wav: Path, ogg: Path) -> None:
    # FFmpeg's built-in Vorbis encoder is stereo-only, so mono beds are
    # written as identical channels; Godot plays them positionally either way.
    subprocess.run(
        [
            ffmpeg, "-nostdin", "-loglevel", "error", "-y", "-i", str(wav),
            "-c:a", "vorbis", "-strict", "experimental", "-q:a", "5",
            "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
            str(ogg),
        ],
        check=True,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--ffmpeg", default=shutil.which("ffmpeg") or "ffmpeg")
    args = parser.parse_args()
    rng = random.Random(0x57494E44)
    renders = {}
    for name, render in (
        ("pad", lambda stem: render_pad(stem)),
        ("bass", lambda stem: render_bass(stem)),
        ("drums", lambda stem: render_drums(stem, rng)),
        ("gust", lambda stem: render_gust(stem, rng)),
        ("lead", lambda stem: render_lead(stem)),
    ):
        stem = Stem(FRAMES)
        render(stem)
        renders[MUSIC_DIR / f"{name}.ogg"] = stem
    renders[AMBIENCE_DIR / "surf.ogg"] = render_surf(rng)
    with tempfile.TemporaryDirectory() as scratch:
        for path, stem in renders.items():
            normalize(stem)
            path.parent.mkdir(parents=True, exist_ok=True)
            wav = Path(scratch) / (path.stem + ".wav")
            write_wav(stem, wav)
            encode(args.ffmpeg, wav, path)
            print(f"{path.relative_to(ROOT)}  {stem.frames / RATE:.2f}s  {path.stat().st_size // 1024} KiB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
