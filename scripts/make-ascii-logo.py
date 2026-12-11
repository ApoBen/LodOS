#!/usr/bin/env python3
# LodOS fastfetch logo (user 12-11): filled heptagon with a serif "L" (Young Serif, OFL) cut out of it, ASCII shaded.
# usage: python3 -I scripts/make-ascii-logo.py <YoungSerif.ttf> <out.txt> [rows=24] [cols=52]
import sys, math
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
fp, out = sys.argv[1], sys.argv[2]
ROWS = int(sys.argv[3]) if len(sys.argv) > 3 else 24
COLS = int(sys.argv[4]) if len(sys.argv) > 4 else 52
S = 1400; cx = cy = S // 2; R = 670; N = 7
poly = [(cx + R * math.sin(2 * math.pi * k / N), cy - R * math.cos(2 * math.pi * k / N)) for k in range(N)]
hept = Image.new("L", (S, S), 0); ImageDraw.Draw(hept).polygon(poly, fill=255)
# polygon's own vertical centre (a 7-gon with a top vertex sits lower than the canvas centre)
ys = [p[1] for p in poly]; pcy = (min(ys) + max(ys)) / 2
f = ImageFont.truetype(fp, 760)
L = Image.new("L", (S, S), 0); dl = ImageDraw.Draw(L)
dl.text((0, 0), "L", font=f, fill=255, stroke_width=14, stroke_fill=255)
x0, y0, x1, y1 = L.getbbox()                      # real ink box -> centre the glyph inside the heptagon
glyph = L.crop((x0, y0, x1, y1)); L = Image.new("L", (S, S), 0)
L.paste(glyph, (int(cx - glyph.width / 2), int(pcy - glyph.height / 2)))
img = ImageChops.subtract(hept, L).filter(ImageFilter.GaussianBlur(2))
small = img.resize((COLS, ROWS), Image.LANCZOS)
ramp = " .'`^\",:;Il!i><~+_-?][}{1)(|/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@"   # 69 levels, no "$" (fastfetch logo escape) = more detail, same rows
lines = ["".join(" " if small.getpixel((x, y)) < 40 else ramp[min(len(ramp) - 1, small.getpixel((x, y)) * len(ramp) // 256)] for x in range(COLS)).rstrip()
         for y in range(ROWS)]
while lines and not lines[0].strip(): lines.pop(0)
while lines and not lines[-1].strip(): lines.pop()
assert len(lines) >= ROWS - 3, "logo too short"
open(out, "w").write("\n".join("$1" + l for l in lines) + "\n")   # $1 = fastfetch logo colour 1 (turquoise)
print("\n".join(lines))
