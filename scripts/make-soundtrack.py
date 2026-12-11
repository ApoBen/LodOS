#!/usr/bin/env python3
"""Code-generated soundtrack + SFX for the LodOS demo video (no samples).

Writes docs/promo/audio/{soundtrack,whoosh,hit}.wav and prints the beat grid.
Deterministic (fixed seed). Needs python3 + numpy, and ffmpeg for loudnorm.
Usage: python3 scripts/make-soundtrack.py [--out-dir DIR] [--spectrogram PNG]
"""
import argparse
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 48000
BPM = 100
BEAT = 60.0 / BPM
BAR = 4 * BEAT            # 2.4 s
DUR = 75.0                # total length, s
BUILD_BAR = 26            # 16th-note hats + riser
FINAL_BAR = 28            # kick stops, resolving tonic chord + impact
N_BARS = int(DUR // BAR) + 1
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rng = np.random.default_rng(677)

# vi-IV-I-V in C major, voiced around C4; the final chord is the tonic.
CHORDS = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]]
FINAL = [48, 52, 55, 60]


def freq(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def mix(buf, sig, start, pan=0.0):
    if sig.ndim == 1:
        a = (pan + 1) * np.pi / 4
        sig = sig[:, None] * np.array([np.cos(a), np.sin(a)])
    i = int(round(start * SR))
    n = min(len(sig), len(buf) - i)
    if n > 0:
        buf[i:i + n] += sig[:n]


def pad(midis, length):
    t = np.arange(int(length * SR)) / SR
    env = np.minimum(1, t / 0.6) * np.clip((length - t) / 1.2, 0, 1)
    out = np.zeros((len(t), 2))
    for m in midis:
        f = freq(m)
        out[:, 0] += np.sin(2 * np.pi * f * 0.997 * t) + 0.4 * np.sin(4 * np.pi * f * 0.997 * t)
        out[:, 1] += np.sin(2 * np.pi * f * 1.003 * t) + 0.4 * np.sin(4 * np.pi * f * 1.003 * t)
    return out * env[:, None] * 0.05


def pluck(midi, dur=0.5):
    t = np.arange(int(dur * SR)) / SR
    f = freq(midi)
    return (np.sin(2 * np.pi * f * t) * np.exp(-t * 7)
            + 0.3 * np.sin(4 * np.pi * f * t) * np.exp(-t * 16)) * 0.25


def kick(dur=0.35):
    t = np.arange(int(dur * SR)) / SR
    phase = 2 * np.pi * np.cumsum(45 + 80 * np.exp(-t * 30)) / SR
    return np.sin(phase) * np.exp(-t * 14) * 0.8


def hat(dur=0.05, amp=0.12):
    n = np.diff(rng.standard_normal(int(dur * SR)), prepend=0.0)
    t = np.arange(len(n)) / SR
    return n / n.std() * np.exp(-t * 90) * amp


def whoosh(dur=0.8):
    n = rng.standard_normal(int(dur * SR))
    t = np.arange(len(n)) / SR
    coef = np.exp(np.linspace(np.log(0.01), np.log(0.4), len(n)))
    y = np.zeros(len(n))
    acc = 0.0
    for i in range(len(n)):
        acc += coef[i] * (n[i] - acc)
        y[i] = acc
    return y / np.abs(y).max() * np.sin(np.pi * t / dur) ** 2 * 0.5


def hit(dur=1.5):
    t = np.arange(int(dur * SR)) / SR
    tone = np.sin(2 * np.pi * np.cumsum(40 + 90 * np.exp(-t * 25)) / SR) * np.exp(-t * 3.5)
    noise = rng.standard_normal(len(t)) * np.exp(-t * 60) * 0.3
    return (tone + noise) * 0.9



HADES_BAR = 19             # Hades scene: rising Turkic throat-singing drone + accelerating frame drum (user 12-11)


def throat(length, f0=55.0, notes=(8, 9, 12, 9, 8, 6, 8, 12)):   # A1 drone; harmonics 6/8/9/12 = E/A/B/E, in key (no 10th = C#)
    """Overtone ('gırtlak', khöömei-like) voice: harmonic drone of f0 with a vowel formant plus a narrow
    whistling peak that walks over the harmonics in `notes` (one step per beat)."""
    t = np.arange(int(length * SR)) / SR
    step = (t / BEAT).astype(int) % len(notes)
    peak = np.array(notes, dtype=float)[step] * f0
    vib = 1 + 0.004 * np.sin(2 * np.pi * 5.2 * t)
    y = np.zeros(len(t))
    for k in range(1, 17):                       # top harmonic ~880 Hz: warm, not shrill
        fk = k * f0
        vowel = np.exp(-((fk - 330.0) / 260.0) ** 2) * 0.9 + 0.3 / k
        whistle = 0.45 * np.exp(-((fk - peak) / (0.5 * f0)) ** 2)
        y += (vowel + whistle) * np.sin(2 * np.pi * fk * vib * t + k)
    env = np.minimum(1, t / 1.5) * np.minimum(1, (length - t) / 1.0)
    y = y * env / 12.0
    return np.stack([y * 0.95, y], axis=1)


def davul(amp=0.7):
    """Frame-drum hit: low pitch-dropping tone + short noise skin."""
    n = int(0.45 * SR); t = np.arange(n) / SR
    f = 75 + 70 * np.exp(-t * 30)
    y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)
    y += 0.25 * rng.standard_normal(n) * np.exp(-t * 60)
    y *= amp
    return np.stack([y, y], axis=1)

def write_wav(path, buf):
    buf = buf if buf.ndim == 2 else np.repeat(buf[:, None], 2, axis=1)
    pcm = (np.clip(buf, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def soundtrack():
    n = int(DUR * SR)
    buf = np.zeros((n, 2))
    arp_pattern = [0, 1, 2, 1]
    mix(buf, pad(FINAL, DUR - FINAL_BAR * BAR), FINAL_BAR * BAR)
    for bar in range(FINAL_BAR):
        t0 = bar * BAR
        mix(buf, pad(CHORDS[bar % 4], BAR + 1.2), t0)
        chord = CHORDS[bar % 4]
        gain = 0.5 if bar < 4 else 1.0
        for j in range(8):
            note = chord[arp_pattern[j % 4]] + 12
            mix(buf, pluck(note) * gain, t0 + j * BEAT / 2, pan=-0.5 if j % 2 == 0 else 0.5)
        if bar >= 4:
            for q in range(4):
                mix(buf, kick(), t0 + q * BEAT)
        if 4 <= bar < BUILD_BAR:
            for j in range(8):
                mix(buf, hat(), t0 + j * BEAT / 2, pan=rng.uniform(-0.6, 0.6))
        if BUILD_BAR <= bar < FINAL_BAR:
            for j in range(16):
                mix(buf, hat(amp=0.08), t0 + j * BEAT / 4, pan=rng.uniform(-0.6, 0.6))
    # Hades: throat drone rises over the build and dissolves into the calm final chord
    mix(buf, throat(FINAL_BAR * BAR - HADES_BAR * BAR + 2.0) * 0.7, HADES_BAR * BAR)
    for bar in range(HADES_BAR, FINAL_BAR):
        per = 2 if bar < HADES_BAR + 3 else 4 if bar < BUILD_BAR else 8      # half notes -> quarters -> eighths
        for j in range(per):
            mix(buf, davul(0.45 + 0.35 * (bar - HADES_BAR) / (FINAL_BAR - HADES_BAR)), bar * BAR + j * BAR / per,
                pan=-0.25 if j % 2 else 0.25)
    mix(buf, whoosh(), BUILD_BAR * BAR - 0.8)
    mix(buf, hit(), FINAL_BAR * BAR)
    fade = np.minimum(1, np.arange(n) / (0.5 * SR))
    buf *= fade[:, None]
    buf *= 0.7 / np.abs(buf).max()
    assert np.isfinite(buf).all()
    return buf


def loudnorm(src, dst):
    cmd = ["ffmpeg", "-y", "-loglevel", "error", "-i", src,
           "-af", "loudnorm=I=-16:TP=-2:LRA=11", "-ar", str(SR), "-c:a", "pcm_s16le", dst]
    subprocess.run(cmd, check=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out-dir", default=os.path.join(ROOT, "docs/promo/audio"))
    ap.add_argument("--spectrogram", default=None,
                    help="also render a spectrogram PNG of the soundtrack (ffmpeg showspectrumpic)")
    args = ap.parse_args()
    os.makedirs(args.out_dir, exist_ok=True)

    st = soundtrack()
    with tempfile.TemporaryDirectory() as tmp:
        pre = os.path.join(tmp, "pre.wav")
        write_wav(pre, st)
        loudnorm(pre, os.path.join(args.out_dir, "soundtrack.wav"))

    for name, sfx in (("whoosh.wav", whoosh()), ("hit.wav", hit())):
        write_wav(os.path.join(args.out_dir, name), sfx * 0.89 / np.abs(sfx).max())

    starts = ", ".join(f"{b}:{b * BAR:.1f}s" for b in range(N_BARS))
    print(f"BPM {BPM}, {BAR:.1f} s/bar, bars: {starts}")
    print(f"sections: intro 0-3, groove 4-{BUILD_BAR - 1}, build {BUILD_BAR}-{FINAL_BAR - 1}, "
          f"final from bar {FINAL_BAR} ({FINAL_BAR * BAR:.1f}s)")

    if args.spectrogram:
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error",
                        "-i", os.path.join(args.out_dir, "soundtrack.wav"),
                        "-lavfi", "showspectrumpic=s=1200x600:legend=1", args.spectrogram],
                       check=True)


if __name__ == "__main__":
    main()
