#!/bin/bash
# Claude harcamadan durum: bash orch/durum.sh
O=/mnt/SSD/LodOS/orch; S=$O/state; now=$(date +%s)
echo "== $(date '+%F %H:%M')"
echo "Çalışan: $(ls $S/running 2>/dev/null | tr '\n' ' ')"
for t in $(ls $S/running 2>/dev/null); do echo "  $t: $(grep -m1 '^title:' $O/tasks/$t.md | cut -c8-90)"; done
echo "Son olaylar:"; grep -E ' (DONE|FAIL|RUN) T' $O/logs/runner.log | tail -8 | sed 's/^2026-[0-9-]* /  /'
set -a; . $O/local/env 2>/dev/null; set +a
adb -s "$ANDROID_SERIAL" get-state >/dev/null 2>&1 && echo "Telefon: bağlı, pil $(adb -s "$ANDROID_SERIAL" shell dumpsys battery | grep -m1 level | tr -dc 0-9)%" || echo "Telefon: yok"
u=""; for f in $(ls -t $(find ~/.codex/sessions -name '*.jsonl' -mmin -1440 2>/dev/null) 2>/dev/null); do u=$(grep -o '"primary":{"used_percent":[0-9.]*' $f | tail -1 | grep -o '[0-9.]*$'); [ -n "$u" ] && break; done
echo "Codex aylık: %${u:-?} $( [ -f $O/CODEX_OFF ] && echo KAPALI)"
a=$(cat $S/agy_limited_until 2>/dev/null || echo 0); [ "$a" -gt "$now" ] && echo "agy: bekleme $(( (a-now)/60 )) dk" || echo "agy: açık"
echo "Sırada: $(grep -l '^status: \(todo\|doing\)' $O/tasks/T*.md | xargs -n1 basename | sed 's/.md//' | tr '\n' ' ')"
