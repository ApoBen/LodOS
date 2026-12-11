#!/bin/bash
# Guarded phone screen recording for demo videos (user 12-11). Same privacy guard as lodos-screencap.sh:
# records only while LodOS is in front and no notification is on screen; every second that fails the guard
# (plus a margin) is CUT OUT before the clip is kept, and the raw recording is deleted from phone and PC.
# usage: scripts/lodos-screenrecord.sh <out.mp4> [seconds=60]   (exit 3 = refused / nothing kept)
# shortcut: guard is polled ~every 1-2 s (dumpsys is slow), so a popup shorter than the poll gap could slip
#           between polls; MARGIN seconds around every bad poll are cut. Upgrade = SystemUI event stream.
set -euo pipefail
out=${1:?usage: $0 <out.mp4> [seconds]}; secs=${2:-60}; MARGIN=${MARGIN:-3}
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=(-s "$ANDROID_SERIAL")
source "$(dirname "${BASH_SOURCE[0]}")/lodos-guard.sh"
[[ $secs -le 180 ]] || { echo "max 180 s per clip (Android screenrecord limit)" >&2; exit 2; }

check_windows && lodos_front || { echo "lodos-screenrecord: REFUSED, LodOS not in front or notification on screen" >&2; exit 3; }

tmp=$(mktemp -d); remote=/sdcard/lodos-rec-$$.mp4
cleanup() { "${ADB[@]}" shell rm -f "$remote" >/dev/null 2>&1 || true; rm -rf "$tmp"; }
trap cleanup EXIT

"${ADB[@]}" shell screenrecord --bit-rate 20000000 --time-limit "$secs" "$remote" &
rec=$!
t0=$(date +%s.%N); : > "$tmp/bad"
while kill -0 $rec 2>/dev/null; do
  t=$(awk -v a="$(date +%s.%N)" -v b="$t0" 'BEGIN{printf "%.2f", a-b}')
  if ! { check_windows && lodos_front; }; then echo "$t" >> "$tmp/bad"; echo "guard: bad at ${t}s (will be cut)" >&2; fi
  sleep ${POLL:-2}   # dumpsys polling steals frames from screenrecord; MARGIN covers the gap
done
wait $rec || true
sleep 1
"${ADB[@]}" pull -q "$remote" "$tmp/raw.mp4" >/dev/null || { echo "pull failed" >&2; exit 1; }

dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$tmp/raw.mp4")
# keep = [0,dur] minus [bad-MARGIN, bad+MARGIN]
keep=$(python3 -I - "$tmp/bad" "$dur" "$MARGIN" <<'PY'
import sys
bad=[float(x) for x in open(sys.argv[1]) if x.strip()]; dur=float(sys.argv[2]); m=float(sys.argv[3])
cuts=sorted((max(0,b-m),min(dur,b+m)) for b in bad); keep=[]; t=0.0
for a,b in cuts:
    if a>t: keep.append((t,a))
    t=max(t,b)
if t<dur: keep.append((t,dur))
print(" ".join(f"{a:.2f}-{b:.2f}" for a,b in keep if b-a>=1.0))
PY
)
[[ -n "$keep" ]] || { echo "lodos-screenrecord: nothing clean to keep" >&2; exit 3; }
i=0; : > "$tmp/list"
for seg in $keep; do
  a=${seg%-*}; b=${seg#*-}; i=$((i+1))
  ffmpeg -nostdin -v error -y -ss "$a" -to "$b" -i "$tmp/raw.mp4" -an -c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p "$tmp/s$i.mp4"
  echo "file '$tmp/s$i.mp4'" >> "$tmp/list"
done
ffmpeg -nostdin -v error -y -f concat -safe 0 -i "$tmp/list" -c copy "$out"
echo "lodos-screenrecord: kept $keep of ${dur}s -> $out"
