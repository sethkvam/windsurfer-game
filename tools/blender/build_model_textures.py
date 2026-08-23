#!/usr/bin/env python3
"""Build deterministic, original Windfall model texture packs.

This module intentionally depends only on Python's standard library so it can
run either with system Python or Blender's bundled Python.  The PNG writer uses
fixed filters, chunk order, and compression settings.  All artwork is analytic:
there are no source images, fonts, random state, timestamps, or network inputs.

Run from any directory with::

    python3 tools/blender/build_model_textures.py
"""

from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path
import struct
import zlib


REPO_ROOT = Path(__file__).resolve().parents[2]
TEXTURE_ROOT = REPO_ROOT / "godot/assets/textures/models"
MANIFEST_PATH = TEXTURE_ROOT / "model_texture_manifest.json"

STYLES = ("coastal_ink", "natural_realism", "stormglass")
STANDARD_RESOLUTIONS = {
    "hero_board": 1024,
    "hero_sail": 1024,
    "hero_rider": 1024,
    "course_trim": 512,
    "reef": 512,
}
HIGH_RESOLUTIONS = {
    "hero_board": 2048,
    "hero_sail": 2048,
    "hero_rider": 2048,
    "course_trim": 1024,
    "reef": 1024,
}
TIERS = {
    "standard": {
        "directory": "",
        "resolutions": STANDARD_RESOLUTIONS,
        "analytic_sample_scale": 2,
    },
    "high": {
        "directory": "high",
        "resolutions": HIGH_RESOLUTIONS,
        "analytic_sample_scale": 2,
    },
}
MAPS = ("basecolor", "normal", "orm", "customization", "condition")

STYLE_READS = {
    "coastal_ink": (
        "Warm marine paper, broad navy brush sweeps, hand-drawn seams, and "
        "coral registration marks."
    ),
    "natural_realism": (
        "Pristine marine composite, neoprene, carbon twill, sail film, "
        "anodized hardware, painted course trim, and mineral reef strata."
    ),
    "stormglass": (
        "Wet dark technical surfaces with restrained cyan-violet prism lines, "
        "rain rings, sealed seams, and low-gloss instrument grids."
    ),
}

# The family index deliberately changes seam scales and mark placement while
# remaining independent of dict/hash iteration behavior.
ATLAS_INDEX = {name: index for index, name in enumerate(STANDARD_RESOLUTIONS)}
STYLE_INDEX = {name: index for index, name in enumerate(STYLES)}
TAU = math.tau
# A two-pixel analytic footprint keeps generation bounded while preserving
# deterministic crisp marks. Because High doubles the canvas in each axis, it
# still carries twice the linear authored detail of Standard.


def _clamp8(value: float | int) -> int:
    return max(0, min(255, int(round(value))))


def _mix(a: float, b: float, amount: float) -> float:
    return a + (b - a) * amount


def _smoothstep(edge0: float, edge1: float, value: float) -> float:
    if edge0 == edge1:
        return float(value >= edge1)
    amount = max(0.0, min(1.0, (value - edge0) / (edge1 - edge0)))
    return amount * amount * (3.0 - 2.0 * amount)


def _line_distance(
    u: float,
    v: float,
    ax: float,
    ay: float,
    bx: float,
    by: float,
) -> float:
    dx = bx - ax
    dy = by - ay
    denominator = dx * dx + dy * dy
    if denominator <= 1.0e-12:
        return math.hypot(u - ax, v - ay)
    amount = max(0.0, min(1.0, ((u - ax) * dx + (v - ay) * dy) / denominator))
    return math.hypot(u - (ax + dx * amount), v - (ay + dy * amount))


def _windfall_mark(u: float, v: float, family: int) -> float:
    """Return antialiased coverage for an original WF wind-rune mark."""
    centre_u = 0.50 + ((family % 3) - 1) * 0.055
    centre_v = 0.50 + ((family // 2) - 1) * 0.045
    scale = 0.13 if family < 3 else 0.18
    x = (u - centre_u) / scale
    y = (v - centre_v) / scale
    segments = (
        (-0.90, 0.58, -0.55, -0.58),
        (-0.55, -0.58, -0.17, 0.18),
        (-0.17, 0.18, 0.14, -0.58),
        (0.14, -0.58, 0.42, 0.58),
        (0.42, 0.58, 0.92, 0.58),
        (0.42, 0.08, 0.82, 0.08),
    )
    distance = min(_line_distance(x, y, *segment) for segment in segments)
    slash = _line_distance(x, y, -0.98, -0.80, 0.98, 0.80)
    distance = min(distance, slash) if x > 0.62 else distance
    return 1.0 - _smoothstep(0.050, 0.075, distance)


def _technical_marks(u: float, v: float, family: int) -> float:
    """Tick-ring and datum coverage used as fictional Windfall tech graphics."""
    centre_u = 0.50 + ((family % 3) - 1) * 0.055
    centre_v = 0.50 + ((family // 2) - 1) * 0.045
    x = u - centre_u
    y = v - centre_v
    radius = math.hypot(x, y)
    ring = 1.0 - _smoothstep(0.0025, 0.0065, abs(radius - (0.172 if family < 3 else 0.23)))
    angle = (math.atan2(y, x) / TAU) % 1.0
    ticks = 1.0 if (angle * 24.0) % 1.0 < 0.22 else 0.0
    ring *= ticks
    datum = max(
        1.0 - _smoothstep(0.0015, 0.0045, abs(x)) if abs(y) < 0.022 else 0.0,
        1.0 - _smoothstep(0.0015, 0.0045, abs(y)) if abs(x) < 0.022 else 0.0,
    )
    return max(ring, datum)


def _coarse_wave(u: float, v: float, family: int) -> float:
    return (
        math.sin(TAU * (u * (1.7 + family * 0.13) + v * 0.42)) * 0.55
        + math.sin(TAU * (v * (3.1 + family * 0.21) - u * 0.28)) * 0.28
        + math.sin(TAU * ((u + v) * 7.0 + family * 0.17)) * 0.17
    )


def _seam(u: float, v: float, family: int) -> float:
    frequency = 5.0 + family
    curve = v - (0.20 + 0.58 * u + 0.035 * math.sin(TAU * (u * 2.0 + family * 0.11)))
    diagonal = 1.0 - _smoothstep(0.003, 0.012, abs(curve))
    dash = 1.0 if ((u * frequency * 3.0 + v * 2.0) % 1.0) < 0.68 else 0.22
    grid_u = 1.0 - _smoothstep(0.0015, 0.0055, abs((u * frequency) % 1.0 - 0.5))
    grid_v = 1.0 - _smoothstep(0.0015, 0.0055, abs((v * (frequency - 1.0)) % 1.0 - 0.5))
    return max(diagonal * dash, max(grid_u, grid_v) * 0.35)


def _height(style: str, atlas: str, u: float, v: float) -> float:
    family = ATLAS_INDEX[atlas]
    if style == "coastal_ink":
        brush = abs(math.sin(TAU * (u * 2.2 + v * 0.65 + family * 0.09)))
        hatch = math.sin(TAU * (u * 31.0 + v * 29.0)) * 0.10
        return _coarse_wave(u, v, family) * 0.34 + brush * 0.16 + hatch + _seam(u, v, family) * 0.28
    if style == "natural_realism":
        if atlas == "reef":
            strata = math.sin(TAU * (v * 8.0 + u * 1.2))
            grains = math.sin(TAU * u * 19.0) * math.sin(TAU * v * 17.0)
            return strata * 0.42 + grains * 0.16 + _coarse_wave(u, v, family) * 0.22
        if atlas == "hero_sail":
            film = math.sin(TAU * (u * 13.0 + v * 0.7)) * 0.12
            return film + _seam(u, v, family) * 0.52 + _coarse_wave(u, v, family) * 0.08
        # Composite twill for the board, neoprene weave for the rider, and
        # powder-coated/anodized micro ridges for course hardware.
        weave = math.sin(TAU * (u + v) * (30.0 if atlas == "hero_board" else 22.0))
        counter = math.sin(TAU * (u - v) * (30.0 if atlas == "hero_board" else 22.0))
        return weave * counter * 0.18 + _seam(u, v, family) * 0.36 + _coarse_wave(u, v, family) * 0.08
    # Stormglass: wet skin, rain rings, sealed technical grid.
    ring_x = (u * (4.0 + family * 0.2)) % 1.0 - 0.5
    ring_y = (v * (4.0 + family * 0.17)) % 1.0 - 0.5
    rain_ring = math.sin(TAU * math.hypot(ring_x, ring_y) * 5.0) * 0.16
    prism = math.sin(TAU * (u * 9.0 - v * 7.0 + family * 0.13)) * 0.08
    return rain_ring + prism + _seam(u, v, family) * 0.46


def _palette(style: str, atlas: str) -> tuple[tuple[int, int, int], tuple[int, int, int], tuple[int, int, int]]:
    if style == "coastal_ink":
        palettes = {
            "hero_board": ((226, 221, 196), (17, 49, 65), (224, 74, 53)),
            "hero_sail": ((215, 225, 207), (19, 62, 78), (235, 91, 55)),
            "hero_rider": ((43, 66, 76), (224, 216, 188), (226, 83, 54)),
            "course_trim": ((224, 211, 174), (16, 53, 68), (232, 90, 48)),
            "reef": ((93, 110, 103), (24, 57, 64), (190, 174, 122)),
        }
    elif style == "natural_realism":
        palettes = {
            "hero_board": ((213, 222, 218), (30, 47, 53), (19, 126, 154)),
            "hero_sail": ((186, 207, 205), (32, 61, 69), (220, 83, 42)),
            "hero_rider": ((25, 37, 43), (68, 91, 98), (218, 139, 53)),
            "course_trim": ((214, 202, 170), (31, 54, 64), (204, 65, 38)),
            "reef": ((77, 87, 82), (42, 56, 55), (122, 132, 92)),
        }
    else:
        palettes = {
            "hero_board": ((24, 36, 44), (7, 17, 25), (39, 196, 203)),
            "hero_sail": ((20, 34, 45), (5, 13, 23), (116, 102, 210)),
            "hero_rider": ((18, 27, 35), (6, 14, 21), (38, 181, 191)),
            "course_trim": ((25, 37, 44), (7, 16, 23), (128, 83, 198)),
            "reef": ((28, 37, 42), (10, 19, 25), (35, 128, 140)),
        }
    return palettes[atlas]


def _region_weights(style: str, atlas: str, u: float, v: float) -> tuple[float, float, float]:
    family = ATLAS_INDEX[atlas]
    wave = _coarse_wave(u, v, family)
    seam = _seam(u, v, family)
    mark = max(_windfall_mark(u, v, family), _technical_marks(u, v, family))
    if style == "coastal_ink":
        brush_edge = math.sin(TAU * (u * 1.8 + v * 0.55 + 0.08 * wave + family * 0.07))
        secondary = _smoothstep(-0.20, 0.28, brush_edge)
        accent = max(mark, seam * (0.75 if int((u + v) * 12.0) % 3 == 0 else 0.20))
    elif style == "natural_realism":
        panel = math.sin(TAU * (u * (2.0 + family * 0.2) - v * 0.65))
        secondary = _smoothstep(0.12, 0.52, panel) * (0.72 if atlas != "reef" else 0.48)
        accent = max(mark * 0.82, seam * 0.54)
    else:
        panel = math.sin(TAU * (u * 3.0 - v * 2.0 + family * 0.13))
        secondary = _smoothstep(0.42, 0.82, panel) * 0.55
        prism_line = 1.0 - _smoothstep(0.004, 0.014, abs(((u * 1.1 + v * 0.9) % 0.24) - 0.12))
        accent = max(mark * 0.72, prism_line * 0.62, seam * 0.30)
    primary = max(0.0, 1.0 - secondary - accent * 0.45)
    return primary, min(1.0, secondary), min(1.0, accent)


def _basecolor(style: str, atlas: str, u: float, v: float) -> tuple[int, int, int, int]:
    family = ATLAS_INDEX[atlas]
    primary, secondary, accent = _region_weights(style, atlas, u, v)
    base, dark, highlight = _palette(style, atlas)
    texture = _coarse_wave(u, v, family)
    if style == "coastal_ink":
        value = 6.0 * texture + 3.0 * math.sin(TAU * (u * 42.0 + v * 2.0))
    elif style == "natural_realism":
        value = 4.0 * texture + 2.0 * math.sin(TAU * (u + v) * 24.0)
    else:
        wet = max(0.0, math.sin(TAU * (u * 2.0 + v * 3.0)))
        value = 7.0 * wet + 2.0 * texture
        # Restrained spectral drift in Stormglass accents.
        highlight = (
            _clamp8(highlight[0] + 26.0 * max(0.0, math.sin(TAU * (u + v)))),
            _clamp8(highlight[1] + 18.0 * max(0.0, math.sin(TAU * (u + v + 0.33)))),
            _clamp8(highlight[2] + 22.0 * max(0.0, math.sin(TAU * (u + v + 0.66)))),
        )
    color = []
    for channel in range(3):
        panel = _mix(base[channel], dark[channel], secondary)
        panel = _mix(panel, highlight[channel], accent)
        color.append(_clamp8(panel + value))
    return color[0], color[1], color[2], 255


def _normal(style: str, atlas: str, u: float, v: float, resolution: int) -> tuple[int, int, int, int]:
    step = 1.0 / resolution
    left = _height(style, atlas, max(0.0, u - step), v)
    right = _height(style, atlas, min(1.0, u + step), v)
    down = _height(style, atlas, u, max(0.0, v - step))
    up = _height(style, atlas, u, min(1.0, v + step))
    strength = 2.1 if style == "coastal_ink" else (1.25 if style == "natural_realism" else 1.70)
    nx = -(right - left) * strength
    ny = -(up - down) * strength
    nz = 1.0
    length = math.sqrt(nx * nx + ny * ny + nz * nz)
    return (
        _clamp8((nx / length * 0.5 + 0.5) * 255.0),
        _clamp8((ny / length * 0.5 + 0.5) * 255.0),
        _clamp8((nz / length * 0.5 + 0.5) * 255.0),
        255,
    )


def _orm(style: str, atlas: str, u: float, v: float) -> tuple[int, int, int, int]:
    family = ATLAS_INDEX[atlas]
    _primary, secondary, accent = _region_weights(style, atlas, u, v)
    seam = _seam(u, v, family)
    occlusion = 244.0 - seam * 42.0 - max(0.0, -_coarse_wave(u, v, family)) * 13.0
    if style == "coastal_ink":
        roughness = 184.0 + secondary * 29.0 - accent * 34.0
        metallic = 10.0 + accent * (28.0 if atlas == "course_trim" else 4.0)
    elif style == "natural_realism":
        roughness_by_atlas = {
            "hero_board": 82.0,
            "hero_sail": 112.0,
            "hero_rider": 186.0,
            "course_trim": 105.0,
            "reef": 230.0,
        }
        roughness = roughness_by_atlas[atlas] + secondary * 28.0 - accent * 20.0
        metallic = accent * (180.0 if atlas in ("hero_board", "course_trim") else 28.0)
    else:
        wet = _smoothstep(0.2, 0.85, math.sin(TAU * (u * 2.0 + v * 3.0)) * 0.5 + 0.5)
        roughness = 106.0 - wet * 62.0 + secondary * 24.0
        metallic = 28.0 + accent * (112.0 if atlas != "reef" else 34.0)
    return _clamp8(occlusion), _clamp8(roughness), _clamp8(metallic), 255


def _customization(style: str, atlas: str, u: float, v: float) -> tuple[int, int, int, int]:
    primary, secondary, accent = _region_weights(style, atlas, u, v)
    # R/G/B are intentionally non-overlapping-ish author controls, not colors.
    return _clamp8(primary * 255.0), _clamp8(secondary * 255.0), _clamp8(accent * 255.0), 255


def _condition(style: str, atlas: str, u: float, v: float) -> tuple[int, int, int, int]:
    family = ATLAS_INDEX[atlas]
    seam = _seam(u, v, family)
    edge = max(
        _smoothstep(0.58, 0.98, abs(u * 2.0 - 1.0)),
        _smoothstep(0.58, 0.98, abs(v * 2.0 - 1.0)),
    )
    upward_pool = _smoothstep(0.28, 0.92, 1.0 - v + _coarse_wave(u, v, family) * 0.08)
    wetness = 0.34 + upward_pool * 0.48 + seam * 0.12
    salt_dirt = 0.18 + seam * 0.48 + (0.20 if atlas == "reef" else 0.0)
    abrasion = 0.12 + edge * 0.68 + seam * 0.12
    if style == "stormglass":
        wetness = min(1.0, wetness + 0.14)
    elif style == "coastal_ink":
        salt_dirt = min(1.0, salt_dirt + 0.08)
    return _clamp8(wetness * 255.0), _clamp8(salt_dirt * 255.0), _clamp8(abrasion * 255.0), 255


def _pixel(style: str, atlas: str, map_name: str, x: int, y: int, resolution: int) -> tuple[int, int, int, int]:
    # Pixel-centre sampling keeps all analytic lines symmetric and avoids a
    # special-case discontinuity at exactly 0/1.
    u = (x + 0.5) / resolution
    v = (y + 0.5) / resolution
    if map_name == "basecolor":
        return _basecolor(style, atlas, u, v)
    if map_name == "normal":
        return _normal(style, atlas, u, v, resolution)
    if map_name == "orm":
        return _orm(style, atlas, u, v)
    if map_name == "customization":
        return _customization(style, atlas, u, v)
    return _condition(style, atlas, u, v)


def _chunk(chunk_type: bytes, payload: bytes) -> bytes:
    return (
        struct.pack(">I", len(payload))
        + chunk_type
        + payload
        + struct.pack(">I", zlib.crc32(chunk_type + payload) & 0xFFFFFFFF)
    )


def _write_png(
    path: Path,
    style: str,
    atlas: str,
    map_name: str,
    resolution: int,
    analytic_sample_scale: int,
) -> None:
    compressor = zlib.compressobj(level=9, method=zlib.DEFLATED, wbits=15, memLevel=9, strategy=zlib.Z_DEFAULT_STRATEGY)
    compressed_parts: list[bytes] = []
    sample_resolution = resolution // analytic_sample_scale
    for sample_y in range(sample_resolution):
        scanline = bytearray(1 + resolution * 4)
        # Fixed filter type 0 makes the PNG encoder reproducible and trivial to
        # audit. Deflate still removes the substantial analytic repetition.
        scanline[0] = 0
        offset = 1
        for sample_x in range(sample_resolution):
            pixel = bytes(_pixel(style, atlas, map_name, sample_x, sample_y, sample_resolution))
            for _repeat_x in range(analytic_sample_scale):
                scanline[offset : offset + 4] = pixel
                offset += 4
        for _repeat_y in range(analytic_sample_scale):
            compressed = compressor.compress(scanline)
            if compressed:
                compressed_parts.append(compressed)
    compressed_parts.append(compressor.flush(zlib.Z_FINISH))

    signature = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", resolution, resolution, 8, 6, 0, 0, 0)
    color_chunk = _chunk(b"sRGB", b"\x00") if map_name == "basecolor" else _chunk(b"gAMA", struct.pack(">I", 100000))
    payload = signature + _chunk(b"IHDR", ihdr) + color_chunk + _chunk(b"IDAT", b"".join(compressed_parts)) + _chunk(b"IEND", b"")
    path.write_bytes(payload)


def _texture_entry(
    path: Path,
    tier: str,
    style: str,
    atlas: str,
    map_name: str,
    resolution: int,
) -> dict[str, object]:
    return {
        "tier": tier,
        "style": style,
        "atlas": atlas,
        "map": map_name,
        "file": str(path.relative_to(REPO_ROOT)),
        "width": resolution,
        "height": resolution,
        "channels": "RGBA8",
        "color_space": "sRGB" if map_name == "basecolor" else "linear",
        "bytes": path.stat().st_size,
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }


def build() -> dict[str, object]:
    TEXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    entries: list[dict[str, object]] = []
    bytes_by_tier: dict[str, int] = {}
    count_by_tier: dict[str, int] = {}
    for tier, tier_config in TIERS.items():
        tier_root = TEXTURE_ROOT / str(tier_config["directory"])
        resolutions = tier_config["resolutions"]
        analytic_sample_scale = int(tier_config["analytic_sample_scale"])
        tier_entries: list[dict[str, object]] = []
        for style in STYLES:
            style_dir = tier_root / style
            style_dir.mkdir(parents=True, exist_ok=True)
            for atlas, resolution in resolutions.items():
                for map_name in MAPS:
                    path = style_dir / f"{atlas}_{map_name}.png"
                    _write_png(path, style, atlas, map_name, resolution, analytic_sample_scale)
                    tier_entries.append(_texture_entry(path, tier, style, atlas, map_name, resolution))
        entries.extend(tier_entries)
        bytes_by_tier[tier] = sum(int(entry["bytes"]) for entry in tier_entries)
        count_by_tier[tier] = len(tier_entries)

    manifest = {
        "schema": 2,
        "generator": "tools/blender/build_model_textures.py",
        "generator_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "texture_root": "godot/assets/textures/models",
        "style_list": list(STYLES),
        "style_reads": STYLE_READS,
        "atlas_list": list(STANDARD_RESOLUTIONS),
        "map_list": list(MAPS),
        "tier_list": list(TIERS),
        "tier_resolutions": {
            "standard": STANDARD_RESOLUTIONS,
            "high": HIGH_RESOLUTIONS,
        },
        "analytic_sample_scales": {
            tier: int(config["analytic_sample_scale"])
            for tier, config in TIERS.items()
        },
        "color_spaces": {
            "basecolor": "sRGB",
            "normal": "linear",
            "orm": "linear",
            "customization": "linear",
            "condition": "linear",
        },
        "channel_definitions": {
            "basecolor": {"rgb": "surface color", "a": "opacity, currently opaque"},
            "normal": {"rgb": "OpenGL tangent-space +X +Y +Z", "a": "unused, 1"},
            "orm": {"r": "ambient occlusion", "g": "roughness", "b": "metallic", "a": "unused, 1"},
            "customization": {"r": "primary tint weight", "g": "secondary tint weight", "b": "accent tint weight", "a": "unused, 1"},
            "condition": {"r": "wetness susceptibility", "g": "salt and dirt susceptibility", "b": "abrasion susceptibility", "a": "unused, 1"},
        },
        "art_provenance": "Original analytic Windfall artwork generated from this checked-in script; no external image, font, brand, or random inputs.",
        "texture_count": len(entries),
        "texture_count_by_tier": count_by_tier,
        "total_bytes": sum(bytes_by_tier.values()),
        "total_bytes_by_tier": bytes_by_tier,
        "textures": entries,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({
        "manifest": str(MANIFEST_PATH.relative_to(REPO_ROOT)),
        "texture_count": manifest["texture_count"],
        "total_bytes_by_tier": manifest["total_bytes_by_tier"],
        "generator_sha256": manifest["generator_sha256"],
    }, sort_keys=True))
    return manifest


if __name__ == "__main__":
    build()
