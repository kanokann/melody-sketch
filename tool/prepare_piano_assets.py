#!/usr/bin/env python3
"""Prepare 30 calibrated 48kHz 16-bit stereo PCM WAV assets from Salamander Grand Piano V3."""
from __future__ import annotations

import json
import math
import os
import pathlib
import re
import struct
import sys
import wave

OUT_DIR = pathlib.Path(__file__).resolve().parent.parent / "android/app/src/main/assets/piano"

TARGET_SR = 48000
MAX_FRAMES = TARGET_SR * 6  # 6.0s cap keeps APK compact while preserving sustain
END_FADE_FRAMES = TARGET_SR // 4  # 250ms smooth fade at cap boundary
ONSET_THRESHOLD = int(0.0025 * 8388608)
PRE_ROLL_FRAMES = 16
RAMP_IN_FRAMES = 16

# Measured C8v10.wav fundamental is +90 cents sharp relative to 12-TET 4186.01 Hz;
# SFZ retuned had -38 cents which left it +52 cents sharp. Override C8 to -90 cents.
CALIBRATED_TUNE_OVERRIDES = {
    108: -90,
}

NOTICE_TEXT = """Salamander Grand Piano V3 (Yamaha C5)
Author: Alexander Holm (axeldenstore [at] gmail [dot] com)
License: Creative Commons Attribution 3.0 Unported (CC BY 3.0)
URL: https://creativecommons.org/licenses/by/3.0/

Assets included in assets/piano/:
- 30 root samples (velocity layer v10, MIDI 21 A0 to MIDI 108 C8 in minor thirds)
- Trimmed pre-attack silence, converted from 48kHz 24-bit stereo WAV to 48kHz 16-bit stereo PCM WAV
- Pitch-calibrated via SalamanderGrandPianoV3Retuned.sfz with measured C8 fundamental override (-90 cents)
"""


def parse_sfz_v10(sfz_path: pathlib.Path) -> list[tuple[int, str, int]]:
    text = sfz_path.read_text(encoding="utf-8", errors="ignore")
    entries: list[tuple[int, str, int]] = []
    for line in text.splitlines():
        if "v10.wav" not in line:
            continue
        m_sample = re.search(r"sample=48khz24bit\\(\S+)", line)
        m_key = re.search(r"pitch_keycenter=(\d+)", line)
        m_lo = re.search(r"lokey=(\d+)", line)
        m_hi = re.search(r"hikey=(\d+)", line)
        m_tune = re.search(r"tune=(-?\d+)", line)
        if not m_sample:
            continue
        fname = m_sample.group(1)
        midi = (
            int(m_key.group(1))
            if m_key
            else (int(m_lo.group(1)) + int(m_hi.group(1))) // 2
        )
        tune = CALIBRATED_TUNE_OVERRIDES.get(
            midi, int(m_tune.group(1)) if m_tune else 0
        )
        entries.append((midi, fname, tune))
    entries.sort(key=lambda item: item[0])
    if len(entries) != 30:
        raise RuntimeError(f"Expected 30 v10 entries, found {len(entries)}")
    return entries


def convert_wav(src_path: pathlib.Path, dst_path: pathlib.Path) -> tuple[int, int]:
    with wave.open(str(src_path), "rb") as w:
        sr = w.getframerate()
        ch = w.getnchannels()
        sw = w.getsampwidth()
        total_frames = w.getnframes()
        if sr != TARGET_SR or ch != 2 or sw != 3:
            raise RuntimeError(
                f"Unexpected WAV format in {src_path}: sr={sr}, ch={ch}, sw={sw}"
            )
        raw = w.readframes(total_frames)

    frame_bytes = 6  # 2 channels * 3 bytes
    onset_frame = 0
    for idx in range(0, len(raw) - frame_bytes + 1, frame_bytes):
        l_val = raw[idx] | (raw[idx + 1] << 8) | (raw[idx + 2] << 16)
        if l_val >= 0x800000:
            l_val -= 0x1000000
        r_val = raw[idx + 3] | (raw[idx + 4] << 8) | (raw[idx + 5] << 16)
        if r_val >= 0x800000:
            r_val -= 0x1000000
        if max(abs(l_val), abs(r_val)) > ONSET_THRESHOLD:
            onset_frame = idx // frame_bytes
            break

    start_frame = max(0, onset_frame - PRE_ROLL_FRAMES)
    avail_frames = total_frames - start_frame
    out_frames = min(avail_frames, MAX_FRAMES)
    truncated = avail_frames > MAX_FRAMES

    pcm_out = bytearray(out_frames * 4)
    start_byte = start_frame * frame_bytes
    for f in range(out_frames):
        off = start_byte + f * frame_bytes
        l24 = raw[off] | (raw[off + 1] << 8) | (raw[off + 2] << 16)
        if l24 >= 0x800000:
            l24 -= 0x1000000
        r24 = raw[off + 3] | (raw[off + 4] << 8) | (raw[off + 5] << 16)
        if r24 >= 0x800000:
            r24 -= 0x1000000

        gain = 1.0
        if f < RAMP_IN_FRAMES:
            gain *= 0.5 * (1.0 - math.cos(math.pi * f / RAMP_IN_FRAMES))
        if truncated and f >= out_frames - END_FADE_FRAMES:
            tail_pos = (f - (out_frames - END_FADE_FRAMES)) / END_FADE_FRAMES
            gain *= 0.5 * (1.0 + math.cos(math.pi * tail_pos))

        l16 = max(-32768, min(32767, int(round((l24 / 256.0) * gain))))
        r16 = max(-32768, min(32767, int(round((r24 / 256.0) * gain))))
        struct.pack_into("<hh", pcm_out, f * 4, l16, r16)

    with wave.open(str(dst_path), "wb") as out_w:
        out_w.setnchannels(2)
        out_w.setsampwidth(2)
        out_w.setframerate(TARGET_SR)
        out_w.writeframes(pcm_out)

    return onset_frame, out_frames


def main() -> None:
    raw_src = os.environ.get("SALAMANDER_SRC_DIR") or (
        sys.argv[1] if len(sys.argv) > 1 else ""
    )
    if not raw_src:
        raise SystemExit(
            "Usage: python tool/prepare_piano_assets.py <path-to-SalamanderGrandPianoV3_48khz24bit>"
        )
    src_dir = pathlib.Path(raw_src).resolve()
    sfz_path = src_dir / "SalamanderGrandPianoV3Retuned.sfz"
    wav_src_dir = src_dir / "48khz24bit"

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    entries = parse_sfz_v10(sfz_path)
    tuning: dict[str, int] = {}
    total_bytes = 0
    for midi, fname, tune in entries:
        src = wav_src_dir / fname
        dst = OUT_DIR / f"{midi}.wav"
        onset, frames = convert_wav(src, dst)
        tuning[str(midi)] = tune
        size = dst.stat().st_size
        total_bytes += size
        print(
            f"MIDI {midi:3d} <- {fname:10s} | tune={tune:+4d}c | trimmed_pre={onset:4d} | out_frames={frames:6d} ({frames/TARGET_SR:.2f}s) | {size/1024:.0f} KiB"
        )

    (OUT_DIR / "tuning.json").write_text(
        json.dumps(tuning, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    (OUT_DIR / "NOTICE.txt").write_text(NOTICE_TEXT, encoding="utf-8")
    print(f"Total piano asset size: {total_bytes / (1024 * 1024):.2f} MiB")


if __name__ == "__main__":
    main()
