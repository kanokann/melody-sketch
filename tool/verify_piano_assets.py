#!/usr/bin/env python3
"""Verify integrity, onset latency, format, and tuning calibration of assets/piano/."""
from __future__ import annotations

import json
import math
import pathlib
import struct
import wave

ASSETS_DIR = pathlib.Path(__file__).resolve().parent.parent / "android/app/src/main/assets/piano"
EXPECTED_MIDIS = list(range(21, 109, 3))


def verify_c8_pitch(wav_path: pathlib.Path, tune_cents: int) -> float:
    with wave.open(str(wav_path), "rb") as w:
        sr = w.getframerate()
        raw = w.readframes(min(w.getnframes(), sr // 2))
    samples = [
        (l + r) / 65536.0
        for l, r in struct.iter_unpack("<hh", raw)
    ]
    peak = max(range(len(samples)), key=lambda i: abs(samples[i]))
    seg = samples[peak : min(len(samples), peak + 4096)]
    n = len(seg)
    target = 440.0 * (2.0 ** ((108 - 69) / 12.0))
    best_c = 0.0
    best_mag = -1.0
    for c in range(-150, 151):
        freq = target * (2.0 ** (c / 1200.0))
        w0 = 2.0 * math.pi * freq / sr
        re_s = 0.0
        im_s = 0.0
        for k, x in enumerate(seg):
            win = 0.5 * (1.0 - math.cos(2.0 * math.pi * k / max(1, n - 1)))
            xw = x * win
            re_s += xw * math.cos(w0 * k)
            im_s -= xw * math.sin(w0 * k)
        mag = re_s * re_s + im_s * im_s
        if mag > best_mag:
            best_mag = mag
            best_c = float(c)
    return best_c + tune_cents


def main() -> None:
    notice = ASSETS_DIR / "NOTICE.txt"
    assert notice.is_file(), "NOTICE.txt missing"
    notice_text = notice.read_text(encoding="utf-8")
    assert "Salamander Grand Piano" in notice_text
    assert "Alexander Holm" in notice_text
    assert "CC BY 3.0" in notice_text

    tuning_path = ASSETS_DIR / "tuning.json"
    assert tuning_path.is_file(), "tuning.json missing"
    tuning = json.loads(tuning_path.read_text(encoding="utf-8"))
    assert len(tuning) == 30, f"Expected 30 tuning keys, got {len(tuning)}"

    for midi in EXPECTED_MIDIS:
        wav_path = ASSETS_DIR / f"{midi}.wav"
        assert wav_path.is_file(), f"Missing {wav_path}"
        assert str(midi) in tuning, f"Missing tuning for {midi}"
        with wave.open(str(wav_path), "rb") as w:
            assert w.getframerate() == 48000, f"{midi}.wav sample rate != 48000"
            assert w.getnchannels() == 2, f"{midi}.wav channels != 2"
            assert w.getsampwidth() == 2, f"{midi}.wav sample width != 2 bytes"
            n_frames = w.getnframes()
            assert n_frames >= 48000, f"{midi}.wav too short: {n_frames}"
            head_raw = w.readframes(min(n_frames, 480))
        frames = list(struct.iter_unpack("<hh", head_raw))
        onset = next(
            (i for i, (l, r) in enumerate(frames) if max(abs(l), abs(r)) > 64),
            None,
        )
        assert onset is not None and onset <= 72, (
            f"{midi}.wav attack onset too late: {onset} frames"
        )

    c8_residual = verify_c8_pitch(ASSETS_DIR / "108.wav", int(tuning["108"]))
    assert abs(c8_residual) <= 5.0, f"C8 residual tuning out of range: {c8_residual} cents"
    print(f"All 30 piano WAV assets verified (48kHz 16-bit stereo, C8 calibrated residual={c8_residual:+.1f}c).")


if __name__ == "__main__":
    main()
