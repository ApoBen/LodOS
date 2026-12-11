#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""LodOS "Altair" wallpapers: striated ribbon surfaces + one bright star, drawn procedurally.

Every size is drawn natively (not cropped) in a centred, aspect-independent coordinate space,
so the same design composes for phone portrait, tablet and desktop landscape.

usage: generate.py [--out DIR] [--preview]
needs: python3, numpy, scipy, pillow
"""
import argparse
import os

import numpy as np
from PIL import Image
from scipy import ndimage

SIZES = {
    "portrait": (1440, 3200),   # 20:9 phones
    "tablet": (2960, 1848),     # 16:10 tablets
    "landscape": (3840, 2160),  # 16:9 desktop / external display
}

THEMES = {
    "dark": dict(bg_top=(6, 12, 14), bg_bottom=(4, 22, 24), ribbon_lo=(18, 120, 78), ribbon_hi=(61, 220, 132),
                 ribbon_alt=(41, 197, 246), glow=0.55, star=(235, 255, 248), stars=True, line=0.55),
    "light": dict(bg_top=(238, 247, 244), bg_bottom=(214, 236, 232), ribbon_lo=(30, 150, 100), ribbon_hi=(61, 220, 132),
                  ribbon_alt=(41, 170, 230), glow=0.25, star=(255, 255, 255), stars=False, line=0.45),
}

# Ribbons in a rotated frame: (offset, amp1, k1, phase1, amp2, k2, phase2, half_width, twist_k, twist_phase, lines, colour_mix)
RIBBONS = [
    (0.55, 0.22, 1.25, 0.4, 0.06, 3.1, 1.0, 0.30, 0.9, 0.2, 46, 0.15),
    (0.95, 0.18, 1.05, 2.1, 0.05, 2.7, 0.3, 0.22, 1.2, 1.4, 34, 0.55),
    (0.20, 0.15, 1.45, 4.0, 0.04, 3.6, 2.2, 0.16, 1.6, 2.6, 26, 0.85),
    # below the landscape frame (|V| > ~1.1): only portrait screens see these, so the lower half is not empty
    (1.55, 0.20, 0.95, 5.1, 0.05, 2.4, 0.7, 0.34, 0.8, 3.3, 52, 0.35),
    (2.15, 0.16, 1.15, 1.2, 0.05, 3.0, 2.9, 0.24, 1.1, 0.6, 38, 0.70),
]
ANGLE = np.deg2rad(-24)
STAR = (0.50, -0.62)   # in min-dimension units from the centre: visible in every aspect


def lerp(a, b, t):
    return a + (b - a) * t


def render(w, h, theme, seed=7):
    th = THEMES[theme]
    m = min(w, h) / 2.0
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    X = (xs - w / 2) / m
    Y = (ys - h / 2) / m
    px = 1.0 / m  # one pixel in model units

    # background: vertical gradient + soft vignette
    t = (ys / (h - 1))[..., None]
    img = lerp(np.array(th["bg_top"], np.float32), np.array(th["bg_bottom"], np.float32), t)
    r = np.sqrt((X * 0.7) ** 2 + (Y * 0.55) ** 2)
    vig = 1.0 - 0.35 * np.clip(r - 0.6, 0, 1.5) / 1.5
    if theme == "dark":
        img *= vig[..., None]

    U = X * np.cos(ANGLE) + Y * np.sin(ANGLE)
    V = -X * np.sin(ANGLE) + Y * np.cos(ANGLE)

    lo = np.array(th["ribbon_lo"], np.float32)
    hi = np.array(th["ribbon_hi"], np.float32)
    alt = np.array(th["ribbon_alt"], np.float32)
    glow_acc = np.zeros((h, w, 3), np.float32)

    for (off, a1, k1, p1, a2, k2, p2, hw, tk, tp, nlines, mix) in RIBBONS:
        centre = off + a1 * np.sin(k1 * U + p1) + a2 * np.sin(k2 * U + p2)
        twist = np.cos(tk * U + tp)                    # -1..1: ribbon turning toward/away from the light
        half = hw * (0.30 + 0.70 * np.sqrt(twist ** 2 + 0.06) / np.sqrt(1.06))  # smooth foreshortening, no kinks
        d = (V - centre) / np.maximum(half, px)        # -1..1 across the ribbon
        edge = (np.abs(V - centre) - half) / px        # signed pixel distance to the edge
        cover = np.clip(0.5 - edge, 0, 1)              # anti-aliased coverage
        if not cover.any():
            continue
        # striation: fine lines across the ribbon width, crisp but anti-aliased
        stripe_phase = (d * 0.5 + 0.5) * nlines
        line_w = np.clip(np.abs(half) / px / nlines, 1e-3, None)   # stripe spacing in pixels
        frac = np.abs(stripe_phase - np.round(stripe_phase)) * line_w
        stripes = np.clip(1.6 - frac, 0, 1)            # ~1.6 px lines
        # lighting: brighter where the ribbon faces the viewer, highlight near one edge
        face = 0.45 + 0.55 * (0.5 + 0.5 * twist)
        spec = np.exp(-((d - 0.55 * np.tanh(4 * twist)) ** 2) / 0.08) * (0.5 + 0.5 * twist)
        along = np.clip(0.5 + 0.35 * U, 0, 1)[..., None]
        base = lerp(lerp(lo, hi, along), alt, mix)
        col = base * (face[..., None] * (0.55 + 0.45 * stripes[..., None])) + 255 * 0.35 * spec[..., None]
        a = cover * (th["line"] * stripes + (1 - th["line"]) * 0.55) * (0.55 + 0.45 * face)
        img = img * (1 - a[..., None]) + col * a[..., None]
        glow_acc += col * (cover * face)[..., None]

    # bloom from the ribbons
    sig = min(w, h) * 0.035
    glow = ndimage.gaussian_filter(glow_acc, sigma=(sig, sig, 0))
    if theme == "dark":
        img = 255 - (255 - img) * (255 - glow * th["glow"] * 0.6) / 255   # screen blend
    else:
        img = img * (1 - 0.08) + glow * 0.08 * th["glow"]

    rng = np.random.default_rng(seed)
    if th["stars"]:
        n = int(w * h / 9000)
        sx = rng.integers(0, w, n)
        sy = rng.integers(0, h, n)
        sb = rng.random(n) ** 3
        field = np.zeros((h, w), np.float32)
        np.add.at(field, (sy, sx), sb * 200)
        field = ndimage.gaussian_filter(field, 0.7)
        img += field[..., None] * np.array([0.85, 1.0, 0.95], np.float32)

    # the one bright star: core + halo + four-point diffraction
    cx, cy = w / 2 + STAR[0] * m, h / 2 + STAR[1] * m
    dx, dy = (xs - cx) / m, (ys - cy) / m
    rr = np.sqrt(dx ** 2 + dy ** 2)
    core = np.exp(-(rr / 0.006) ** 2)
    halo = np.exp(-(rr / 0.06) ** 2) * 0.35 + np.exp(-(rr / 0.22) ** 2) * 0.10
    spikes = (np.exp(-(np.abs(dx) / 0.0025)) * np.exp(-np.abs(dy) / 0.18) +
              np.exp(-(np.abs(dy) / 0.0025)) * np.exp(-np.abs(dx) / 0.18)) * 0.45
    s = np.clip(core + halo + spikes, 0, 1.5)
    star_col = np.array(th["star"], np.float32)
    tint = np.array([0.55, 1.0, 0.85], np.float32) * 255
    img = img + (star_col * core[..., None] + tint * (halo + spikes)[..., None]) * (1.0 if theme == "dark" else 0.6)

    # film grain against banding
    img += rng.normal(0, 1.6, (h, w, 1)).astype(np.float32)
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.dirname(os.path.abspath(__file__)))
    ap.add_argument("--preview", action="store_true", help="also write small PNG previews")
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for theme in THEMES:
        for name, (w, h) in SIZES.items():
            im = render(w, h, theme)
            path = os.path.join(args.out, f"altair-{theme}-{name}.jpg")
            im.save(path, quality=92, optimize=True, progressive=True, subsampling=0)
            print(path, im.size, os.path.getsize(path) // 1024, "KiB")
            if args.preview:
                p = im.copy()
                p.thumbnail((900, 900))
                p.save(os.path.join(args.out, f"preview-{theme}-{name}.png"))


if __name__ == "__main__":
    main()
