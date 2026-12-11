#!/bin/bash
# HyperFrames promo render (T670). Same storyboard as make-promo-video.sh; HyperFrames draws the title/caption/end cards.
# usage: scripts/hyperframes-render.sh <storyboard.txt> <out.mp4>
# storyboard: clip.mp4|start_s|dur_s|caption[|fx] ; fx swaprb; TITLE / END rows = cards. env: TITLE SUB END1 END2 FONT-free.
# Pipeline: ffmpeg frames each clip (trim, blurred 16:9 backdrop, fades) -> docs/promo/hyperframes/template.html filled -> hyperframes render.
# CLI pinned: hyperframes@0.10.34 (Apache-2.0), run via npx, not vendored.
set -euo pipefail
sb=${1:?storyboard}; out=${2:?out.mp4}
out=$(realpath -m "$out")
here=$(cd "$(dirname "$0")/.." && pwd)/docs/promo/hyperframes
HF=(npx --yes hyperframes@0.10.34)
W=1920; H=1080; FPS=30; FGH=820
TITLE=${TITLE:-LodOS}
SUB=${SUB:-A real Linux desktop on your Android phone. No root. One APK.}
END1=${END1:-github.com/ApoBen/LodOS}
END2=${END2:-apoben.github.io/LodOS  ·  Open source · GPL-3.0}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
proj=$tmp/proj; mkdir -p "$proj/assets"
esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' <<<"$1"; }
add() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.3f", a+b}'; }
sub() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.3f", a-b}'; }
: > "$tmp/scenes.html"; : > "$tmp/tl.js"
T=0; n=0
card() { # $1 id $2 start $3 dur $4 big $5 small
  local cls=card-big; (( ${#4} > 12 )) && cls="card-big card-long"
  cat >> "$tmp/scenes.html" <<EOF
      <div class="clip card" data-start="$2" data-duration="$3" data-track-index="0">
        <div id="big$1"><div class="$cls">$(esc "$4")</div><div id="bar$1" class="card-bar"></div></div>
        <div id="sub$1" class="card-sub">$(esc "$5")</div>
      </div>
EOF
  local e; e=$(sub "$(add "$2" "$3")" 0.5)
  cat >> "$tmp/tl.js" <<EOF
  tl.fromTo("#big$1", { opacity: 0, y: 40 }, { opacity: 1, y: 0, duration: 0.8, ease: "power3.out" }, $2 + 0.2);
  tl.fromTo("#bar$1", { scaleX: 0 }, { scaleX: 1, duration: 0.8, ease: "power2.out" }, $2 + 0.5);
  tl.fromTo("#sub$1", { opacity: 0 }, { opacity: 1, duration: 0.6 }, $2 + 0.8);
  tl.to(["#big$1", "#sub$1"], { opacity: 0, duration: 0.4 }, $e);
EOF
}
while IFS="|" read -r clip start dur cap fx; do
  [[ -z "${clip// }" || $clip == \#* ]] && continue
  n=$((n+1))
  case $clip in
    TITLE) card "$n" "$T" "$dur" "$TITLE" "$SUB" ;;
    END)   card "$n" "$T" "$dur" "$END1" "$END2" ;;
    *)
      [[ -f $clip ]] || { echo "missing clip: $clip" >&2; exit 1; }
      fo=$(sub "$dur" 0.3)
      ffmpeg -nostdin -v error -y -ss "$start" -t "$dur" -i "$clip" -filter_complex \
"[0:v]fps=$FPS${fx:+,}${fx/swaprb/colorchannelmixer=rr=0:rb=1:br=1:bb=0},split[a][b];[a]scale=$W:$H:force_original_aspect_ratio=increase,crop=$W:$H,boxblur=30:3,eq=brightness=-0.15[bg];\
[b]scale=$W:$FGH:force_original_aspect_ratio=decrease[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2-60,\
fade=t=in:d=0.3,fade=t=out:st=$fo:d=0.3,format=yuv420p[v]" -map "[v]" -an -c:v libx264 -preset medium -crf 18 -g $FPS "$proj/assets/seg$n.mp4"
      cat >> "$tmp/scenes.html" <<EOF
      <video class="clip" src="assets/seg$n.mp4" data-start="$T" data-duration="$dur" data-track-index="0" muted playsinline></video>
EOF
      if [[ -n "${cap// }" ]]; then
        cat >> "$tmp/scenes.html" <<EOF
      <div class="clip cap" data-start="$T" data-duration="$dur" data-track-index="1"><div id="capbox$n" class="cap-box">$(esc "$cap")</div></div>
EOF
        cat >> "$tmp/tl.js" <<EOF
  tl.fromTo("#capbox$n", { opacity: 0, y: 30 }, { opacity: 1, y: 0, duration: 0.5, ease: "power3.out" }, $(add "$T" 0.3));
  tl.to("#capbox$n", { opacity: 0, duration: 0.4 }, $(sub "$(add "$T" "$dur")" 0.5));
EOF
      fi ;;
  esac
  T=$(add "$T" "$dur")
done < "$sb"
[[ $n -gt 0 ]] || { echo "empty storyboard" >&2; exit 1; }
sed -e "s/__DUR__/$T/" \
    -e "/<!--SCENES-->/{r $tmp/scenes.html" -e 'd}' \
    -e "/<!--TIMELINE-->/{r $tmp/tl.js" -e 'd}' "$here/template.html" > "$proj/index.html"
"${HF[@]}" render --quiet -o "$out" "$proj"
echo "hyperframes-render: $out ($(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out") s, ${W}x${H})"
