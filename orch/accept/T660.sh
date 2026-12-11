#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: RECORDER_GUARDED=1 EDIT_SCRIPT=1 DRAFT=1 FRAMES_REVIEWED=1' orch/tasks/T660.md || { echo "no RESULT"; exit 1; }
[ -x scripts/lodos-screenrecord.sh ] && [ -x scripts/make-promo-video.sh ] || exit 1
grep -q 'check_windows' scripts/lodos-screenrecord.sh || { echo "recorder lacks guard"; exit 1; }
f=$(ls docs/promo/draft/*landscape*.mp4 2>/dev/null | head -1); [ -n "$f" ] || { echo "no draft"; exit 1; }
d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f"); awk -v d="$d" 'BEGIN{exit !(d>=55 && d<=65)}' || { echo "duration $d"; exit 1; }
echo PASS
