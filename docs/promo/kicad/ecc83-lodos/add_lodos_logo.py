#!/usr/bin/env python3
# LodOS promo board: KiCad demo ecc83-pp_v2 (ECC83 tube push-pull preamp) + a 30 mm strip under it with a big LodOS logo.
# Logo geometry from ../lodos-board (heptagon + L). usage: python3 add_lodos_logo.py   (run once on the pristine demo file)
import re, os
H = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(H, "../lodos-board/lodos-board.kicad_pcb")).read()
pcb = os.path.join(H, "ecc83-pp_v2.kicad_pcb"); t = open(pcb).read()
assert "LodOS" not in t, "already added"
# extend the outline: bottom edge y 132.715 -> 162.715 (only inside Edge.Cuts gr_line blocks)
t, n = re.subn(r'\(gr_line\s+\(start [^)]*\)\s+\(end [^)]*\)\s+\(stroke[^()]*\([^)]*\)[^()]*\([^)]*\)\s*\)\s+\(layer "Edge.Cuts"\)',
               lambda m: m.group(0).replace("132.715", "162.715"), t)
assert n == 4, n
t = t.replace("(xy 167.64 132.08) (xy 167.64 91.44) (xy 120.65 91.44) (xy 120.65 132.08)", "(xy 167.64 162.08) (xy 167.64 91.44) (xy 120.65 91.44) (xy 120.65 162.08)")  # GND pour covers the strip (refill with B in pcbnew)
K = 22.0 / 26.0; OX, OY, NX, NY = 70.0, 35.0, 133.5, 147.9     # 26 mm logo at (70,35) -> 22 mm on the strip
out = []
for p in re.findall(r'\(gr_poly \(pts (.*?)\) \(stroke', src):
    v = [(float(x), float(y)) for x, y in re.findall(r'\(xy ([-\d.]+) ([-\d.]+)\)', p)]
    if len({round(x, 2) for x, _ in v}) <= 3: continue                 # square frame in the source
    L = len(v) > 20
    if L:  # source board has the L upside down (potrace y-up): flip
        y0, y1 = min(y for _, y in v), max(y for _, y in v); v = [(x, y0 + y1 - y) for x, y in v]
    xy = " ".join(f"(xy {NX+(x-OX)*K:.3f} {NY+(y-OY)*K:.3f})" for x, y in v)
    out.append(f'\t(gr_poly (pts {xy}) (stroke (width {0.3 if L else 0.8}) (type solid)) (fill {"yes" if L else "no"}) (layer "F.SilkS"))\n')
assert len(out) == 2, len(out)
out.append('\t(gr_text "LodOS" (at 156 146.4) (layer "F.SilkS") (effects (font (size 5 5) (thickness 0.8) (bold yes))))\n')
out.append('\t(gr_text "ECC83 tube preamp" (at 155.5 152.6) (layer "F.SilkS") (effects (font (size 1.35 1.35) (thickness 0.22))))\n')
i = t.rstrip().rfind(")"); open(pcb, "w").write(t[:i] + "".join(out) + ")\n")
print("ok")
