#!/bin/bash
# Promo video editor (user 12-11), ffmpeg only. Title card + phone clips (blurred-background letterbox) + captions + end card.
# usage: scripts/make-promo-video.sh <storyboard.txt> <out.mp4> [landscape|portrait]
# storyboard lines (| separated, # comments):  clip.mp4|start_s|dur_s|caption[|fx]
#   fx (optional): swaprb = swap red/blue channels (cosmetic fix for clips hit by a known R/B rendering bug)
#   special clips: TITLE (title card) and END (end card); start is ignored for them.
# env: AUDIO=<track> mixes a user-provided music track (faded out at the end); TITLE/SUB/END1/END2 override card texts.
set -euo pipefail
sb=${1:?storyboard}; out=${2:?out.mp4}; mode=${3:-landscape}
if [[ $mode == portrait ]]; then W=1080; H=1920; SUBF=34; else W=1920; H=1080; SUBF=26; fi; S=$(( W<H ? W : H ))
FONT=${FONT:-$(fc-match -f '%{file}' 'Outfit:bold')}; FONTR=${FONTR:-$(fc-match -f '%{file}' 'Outfit')}
TITLE=${TITLE:-LodOS}
SUB=${SUB:-A real Linux desktop on your Android phone. No root. One APK.}
END1=${END1:-github.com/ApoBen/LodOS}
END2=${END2:-apoben.github.io/LodOS  ·  Open source · GPL-3.0}
FPS=30; FS=$((S/24)); tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
esc() { sed -e 's/\\/\\\\/g' -e "s/'/\\\\'/g" -e 's/:/\\:/g' -e 's/%/\\%/g' <<<"$1"; }   # drawtext text escaping
BG="0x0b1020"
card() { # $1 out $2 dur $3 big $4 small
  ffmpeg -nostdin -v error -y -f lavfi -i "color=c=$BG:s=${W}x${H}:r=$FPS:d=$2" -vf \
"drawtext=fontfile=$FONT:text='$(esc "$3")':fontcolor=white:fontsize=$((S/6)):x=(w-tw)/2:y=(h/2)-th,\
drawtext=fontfile=$FONTR:text='$(esc "$4")':fontcolor=0xc8d3f5:fontsize=$((S/SUBF)):x=(w-tw)/2:y=(h/2)+$((S/20)),\
fade=t=in:d=0.4,fade=t=out:st=$(awk -v d="$2" 'BEGIN{print d-0.4}'):d=0.4,format=yuv420p" -c:v libx264 -crf 18 "$1"
}
n=0; : > "$tmp/list"
while IFS="|" read -r clip start dur cap fx; do
  [[ -z "${clip// }" || $clip == \#* ]] && continue
  n=$((n+1)); seg="$tmp/seg$n.mp4"
  case $clip in
    TITLE) card "$seg" "$dur" "$TITLE" "$SUB" ;;
    END)   card "$seg" "$dur" "$END1" "$END2" ;;
    *)
      [[ -f $clip ]] || { echo "missing clip: $clip" >&2; exit 1; }
      cf=""; [[ -n "${cap// }" ]] && cf=",drawbox=y=ih-$((S/5)):w=iw:h=$((S/5)):color=black@0.45:t=fill,drawtext=fontfile=$FONT:text='$(esc "$cap")':fontcolor=white:fontsize=$FS:x=(w-tw)/2:y=h-$((S/10))-th/2"
      ffmpeg -nostdin -v error -y -ss "$start" -t "$dur" -i "$clip" -filter_complex \
"[0:v]fps=$FPS${fx:+,}${fx/swaprb/colorchannelmixer=rr=0:rb=1:br=1:bb=0},split[a][b];[a]scale=$W:$H:force_original_aspect_ratio=increase,crop=$W:$H,boxblur=30:3,eq=brightness=-0.15[bg];\
[b]scale=$W:$H:force_original_aspect_ratio=decrease[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2$cf,\
fade=t=in:d=0.3,fade=t=out:st=$(awk -v d="$dur" 'BEGIN{print d-0.3}'):d=0.3,format=yuv420p[v]" \
        -map "[v]" -an -c:v libx264 -preset medium -crf 18 "$seg" ;;
  esac
  echo "file '$seg'" >> "$tmp/list"
done < "$sb"
[[ $n -gt 0 ]] || { echo "empty storyboard" >&2; exit 1; }
ffmpeg -nostdin -v error -y -f concat -safe 0 -i "$tmp/list" -c copy "$tmp/video.mp4"
if [[ -n "${AUDIO:-}" ]]; then
  d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$tmp/video.mp4")
  ffmpeg -nostdin -v error -y -i "$tmp/video.mp4" -i "$AUDIO" -filter_complex "[1:a]atrim=0:$d,afade=t=out:st=$(awk -v d="$d" 'BEGIN{print d-2}'):d=2[a]" \
    -map 0:v -map "[a]" -c:v copy -c:a aac -b:a 192k -shortest "$out"
else
  cp "$tmp/video.mp4" "$out"
fi
echo "make-promo-video: $out ($(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out") s, ${W}x${H})"
