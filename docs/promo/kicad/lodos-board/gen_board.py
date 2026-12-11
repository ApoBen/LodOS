#!/usr/bin/env python3
# Generates lodos-board.kicad_pcb (T674). Logo geometry = scripts/make-ascii-logo.py (heptagon + centred Young Serif L).
# usage: python3 gen_board.py <YoungSerif-Regular.ttf>  (GND plane is written pre-filled; pcbnew Python fill segfaults headless)
import sys, math, subprocess, tempfile, json, os
from PIL import Image, ImageDraw, ImageFont, ImageChops
fp = sys.argv[1]
HERE = os.path.dirname(os.path.abspath(__file__))
S = 1400; cx = cy = S // 2; R = 670; N = 7
poly = [(cx + R * math.sin(2 * math.pi * k / N), cy - R * math.cos(2 * math.pi * k / N)) for k in range(N)]
ys = [p[1] for p in poly]; pcy = (min(ys) + max(ys)) / 2
L = Image.new("L", (S, S), 0); dl = ImageDraw.Draw(L)
dl.text((0, 0), "L", font=ImageFont.truetype(fp, 760), fill=255, stroke_width=14, stroke_fill=255)
x0, y0, x1, y1 = L.getbbox(); glyph = L.crop((x0, y0, x1, y1)); L = Image.new("L", (S, S), 0)
L.paste(glyph, (int(cx - glyph.width / 2), int(pcy - glyph.height / 2)))
with tempfile.TemporaryDirectory() as d:
    pbm = os.path.join(d, "l.pbm"); gj = os.path.join(d, "l.geojson")
    L.point(lambda v: 255 if v > 127 else 0).convert("1").save(pbm)
    subprocess.run(["potrace", "-b", "geojson", "-o", gj, pbm], check=True)
    rings = [r for f in json.load(open(gj))["features"] for r in f["geometry"]["coordinates"]]

NM = {1: 'GND', 2: 'VCC', 3: 'LED'}
K = 26.0 / (2 * R)          # mm per px: heptagon ~26 mm across
OX, OY = 70.0, 35.0         # logo centre on the board, mm
def mm(p): return (OX + (p[0] - cx) * K, OY + (p[1] - pcy) * K)
W, H = 100.0, 70.0          # board size

def pts(seq): return " ".join(f"(xy {x:.3f} {y:.3f})" for x, y in seq)
def poly_silk(seq, w=0.25):
    seq = seq + seq[:1]
    return f'\t(gr_poly (pts {pts(seq)}) (stroke (width {w}) (type solid)) (fill no) (layer "F.SilkS"))\n'

out = ['(kicad_pcb\n\t(version 20260206)\n\t(generator "pcbnew")\n\t(general (thickness 1.6))\n\t(paper "A4")\n',
       '\t(layers (0 "F.Cu" signal) (2 "B.Cu" signal) (9 "F.Adhes" user) (11 "B.Adhes" user) (13 "F.Paste" user) (15 "B.Paste" user) (5 "F.SilkS" user "F.Silkscreen") (7 "B.SilkS" user "B.Silkscreen") (1 "F.Mask" user) (3 "B.Mask" user) (25 "Edge.Cuts" user) (31 "F.CrtYd" user "F.Courtyard") (29 "B.CrtYd" user "B.Courtyard") (35 "F.Fab" user) (33 "B.Fab" user))\n',
       '\t(setup (pad_to_mask_clearance 0))\n',
       '\t(net 0 "")\n\t(net 1 "GND")\n\t(net 2 "VCC")\n\t(net 3 "LED")\n']

out.append(f'\t(gr_rect (start 0 0) (end {W} {H}) (stroke (width 0.15) (type solid)) (fill no) (layer "Edge.Cuts"))\n')
for (x, y) in [(4, 4), (W - 4, 4), (4, H - 4), (W - 4, H - 4)]:
    out.append(f'\t(footprint "MountingHole:MountingHole_3.2mm_M3" (layer "F.Cu") (at {x} {y})\n\t\t(pad "" np_thru_hole circle (at 0 0) (size 3.2 3.2) (drill 3.2) (layers "*.Cu" "*.Mask"))\n\t)\n')

def smd(ref, val, x, y, nets):
    return (f'\t(footprint "Resistor_SMD:R_0603_1608Metric" (layer "F.Cu") (at {x} {y})\n'
            f'\t\t(property "Reference" "{ref}" (at 0 -1.4 0) (layer "F.SilkS") (effects (font (size 0.8 0.8) (thickness 0.12))))\n'
            f'\t\t(property "Value" "{val}" (at 0 1.4 0) (layer "F.Fab") (effects (font (size 0.8 0.8) (thickness 0.12))))\n'
            f'\t\t(pad "1" smd roundrect (at -0.75 0) (size 0.9 0.95) (layers "F.Cu" "F.Mask" "F.Paste") (roundrect_rratio 0.25) (net {nets[0]} "{NM[nets[0]]}"))\n'
            f'\t\t(pad "2" smd roundrect (at 0.75 0) (size 0.9 0.95) (layers "F.Cu" "F.Mask" "F.Paste") (roundrect_rratio 0.25) (net {nets[1]} "{NM[nets[1]]}"))\n\t)\n')

out.append(smd("R1", "330R", 14, 20, (2, 3)))
out.append(smd("R2", "10k", 14, 26, (2, 1)))
out.append(smd("R3", "10k", 14, 32, (3, 1)))
out.append('\t(footprint "Connector_PinHeader_2.54mm:PinHeader_1x04_P2.54mm_Vertical" (layer "F.Cu") (at 14 46)\n\t\t(property "Reference" "J1" (at 0 -2.5 0) (layer "F.SilkS") (effects (font (size 0.8 0.8) (thickness 0.12))))\n')
for i, n in enumerate([1, 1, 1, 1]):
    shape = "rect" if i == 0 else "circle"
    out.append(f'\t\t(pad "{i+1}" thru_hole {shape} (at 0 {i*2.54}) (size 1.7 1.7) (drill 1) (layers "*.Cu" "*.Mask") (net {n} "{NM[n]}"))\n')
out.append('\t)\n')
out.append('\t(segment (start 15.5 20) (end 24 20) (width 0.25) (layer "F.Cu") (net 2))\n')
out.append('\t(segment (start 15.5 26) (end 24 26) (width 0.25) (layer "F.Cu") (net 2))\n')
out.append('\t(segment (start 15.5 32) (end 24 32) (width 0.25) (layer "F.Cu") (net 3))\n')

out.append(f'\t(zone (net 1) (net_name "GND") (layers "B.Cu") (uuid "00000000-0000-0000-0000-00000000a001") (hatch edge 0.5) (connect_pads (clearance 0.4)) (min_thickness 0.2) (filled_areas_thickness no) (fill yes (thermal_gap 0.4) (thermal_bridge_width 0.5)) (polygon (pts (xy 1 1) (xy {W-1} 1) (xy {W-1} {H-1}) (xy 1 {H-1}))) (filled_polygon (layer "B.Cu") (pts (xy 1 1) (xy {W-1} 1) (xy {W-1} {H-1}) (xy 1 {H-1}))))\n')

sil = [mm(p) for p in poly]
out.append(poly_silk(sil, 0.3))
for ring in rings:
    out.append(poly_silk([mm(p) for p in ring[:-1]], 0.2))
out.append(f'\t(gr_text "LodOS" (at {OX} {OY + 16}) (layer "F.SilkS") (effects (font (size 2.2 2.2) (thickness 0.3))))\n')
out.append('\t(embedded_fonts no)\n)\n')

open(os.path.join(HERE, "lodos-board.kicad_pcb"), "w").write("".join(out))
print("rings", len(rings), "written")
