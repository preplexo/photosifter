"""Synthesises every sound effect in PhotoSifter/Sounds from sine waves and noise.

Usage: uv run --with numpy scripts/appstore/generate_sounds.py <output-dir>
Writes WAV files. Convert each one with: afconvert -f caff -d LEI16@44100 in.wav out.caf
"""

import sys
import wave
from pathlib import Path

import numpy as np

RATE = 44100
PEAK = 0.5


def times(duration):
    return np.arange(int(RATE * duration)) / RATE


def pop(duration, start_hz, end_hz, glide, decay):
    t = times(duration)
    hz = end_hz + (start_hz - end_hz) * np.exp(-t / glide)
    phase = 2 * np.pi * np.cumsum(hz) / RATE
    body = np.sin(phase) + 0.18 * np.sin(2 * phase)
    return body * np.minimum(t / 0.002, 1) * np.exp(-t / decay)


def marimba(duration, hz, decay):
    t = times(duration)
    tone = np.sin(2 * np.pi * hz * t) * np.exp(-t / decay)
    tone += 0.28 * np.sin(2 * np.pi * hz * 3.93 * t) * np.exp(-t / (decay * 0.22))
    tone += 0.10 * np.sin(2 * np.pi * hz * 9.2 * t) * np.exp(-t / (decay * 0.07))
    return tone * np.minimum(t / 0.003, 1)


def sequence(duration, notes):
    out = np.zeros(int(RATE * duration))
    for start, samples in notes:
        i = int(RATE * start)
        n = min(len(samples), len(out) - i)
        out[i:i + n] += samples[:n]
    return out


def finish(samples, peak=PEAK):
    fade = int(RATE * 0.04)
    samples = samples.copy()
    samples[-fade:] *= np.linspace(1, 0, fade)
    return samples / np.abs(samples).max() * peak


SOUNDS = {
    "keep": finish(pop(0.30, 430, 880, 0.022, 0.055)),
    "delete": finish(sequence(0.34, [(0, pop(0.14, 392, 523.25, 0.018, 0.04)), (0.075, pop(0.26, 587.33, 783.99, 0.02, 0.06))])),
    "skip": finish(pop(0.20, 760, 1180, 0.016, 0.035), PEAK * 0.55),
    "undo": finish(sequence(0.32, [(0, pop(0.12, 900, 740, 0.02, 0.03)), (0.085, pop(0.2, 700, 520, 0.02, 0.045))]), PEAK * 0.8),
    "finish": finish(sequence(1.9, [(0, marimba(1.2, 523.25, 0.32)), (0.11, marimba(1.2, 659.25, 0.32)), (0.22, marimba(1.2, 783.99, 0.34)), (0.36, marimba(1.5, 1046.5, 0.42))])),
    "finish-kept": finish(sequence(1.3, [(0, marimba(1.0, 440.0, 0.3)), (0.14, marimba(1.1, 587.33, 0.34))]), PEAK * 0.75),
}


def main():
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    for name, samples in SOUNDS.items():
        with wave.open(str(folder / f"{name}.wav"), "wb") as f:
            f.setnchannels(1)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes((samples * 32767).astype("<i2").tobytes())


main()
