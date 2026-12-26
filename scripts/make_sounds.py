#!/usr/bin/env python3
"""Generate the app's sounds (TDD §3.4) as small 16-bit mono WAV files.

    python3 scripts/make_sounds.py        (or: make sounds)

The sounds are synthesized, so no third-party audio is shipped: a soft click for a committed
turn, a shutter-like tick for a captured scan face and a short two-note chime for a solved cube. Output is deterministic, and
scripts/test_make_sounds.py checks that the committed files are current.
"""
import math
import struct
import sys
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / "ios" / "RubikSolver" / "Sounds"


def click():
    """About 25 ms: a damped 2.2 kHz tone with a fast attack, like a soft mechanical tick."""
    n = int(RATE * 0.025)
    return [0.35 * math.sin(2 * math.pi * 2200 * i / RATE) * math.exp(-i / (RATE * 0.004)) * min(1, i / 40)
            for i in range(n)]


def chime():
    """About 0.6 s: two bell-like notes (E6 then A6) with gentle decay."""
    n = int(RATE * 0.6)
    out = []
    for i in range(n):
        t = i / RATE
        s = 0.25 * math.sin(2 * math.pi * 1318.5 * t) * math.exp(-t / 0.18)
        if t >= 0.12:
            u = t - 0.12
            s += 0.25 * math.sin(2 * math.pi * 1760.0 * u) * math.exp(-u / 0.22)
        out.append(s * min(1, i / 60))
    return out


def shutter():
    """About 60 ms: two short noise ticks 30 ms apart, like a camera shutter, from a fixed seed."""
    n = int(RATE * 0.06)
    state = 12345
    out = []
    for i in range(n):
        state = (1103515245 * state + 12345) % 2 ** 31
        noise = state / 2 ** 30 - 1
        t = i / RATE
        envelope = math.exp(-t / 0.003) + 0.7 * (math.exp(-(t - 0.03) / 0.004) if t >= 0.03 else 0)
        out.append(0.3 * noise * envelope * min(1, i / 20))
    return out


SOUNDS = {"turn.wav": click, "solved.wav": chime, "shutter.wav": shutter}


def wav_bytes(samples):
    frames = b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples)
    import io
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(frames)
    return buffer.getvalue()


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, make in SOUNDS.items():
        (OUT / name).write_bytes(wav_bytes(make()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
