#!/usr/bin/env bash
# Power off the PC when every free implementer is out (user rule 2026-11-29):
# no implementer process (`timeout 3h ...` under lodos.service) for 3 checks in a row (~30 min, timer every 10 min).
# Skips while orch/state/coord_busy exists (coord subagent working; ignored if older than 6h) or orch/NO_IDLE_POWEROFF exists.
S=/mnt/SSD/LodOS/orch/state; L=/mnt/SSD/LodOS/orch/logs/runner.log; C=$S/idle_checks
[ -f /mnt/SSD/LodOS/orch/NO_IDLE_POWEROFF ] && exit 0
if [ -f $S/coord_busy ] && [ $(( $(date +%s) - $(stat -c %Y $S/coord_busy) )) -lt 21600 ]; then echo 0 > $C; exit 0; fi
cg=/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/app.slice/lodos.service/cgroup.procs
busy=0
if [ -r "$cg" ]; then
  while read -r p; do tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | grep -q '^timeout ' && { busy=1; break; }; done < "$cg"
else busy=1; fi   # runner not running -> do nothing
[ $busy = 1 ] && { echo 0 > $C; exit 0; }
n=$(( $(cat $C 2>/dev/null || echo 0) + 1 )); echo $n > $C
echo "$(date '+%F %T') IDLE-CHECK $n/3 (no implementer running)" >> $L
[ $n -lt 3 ] && exit 0
a=$(timeout 300 notify-send -u critical -a LodOS -A cancel="İptal et" --wait "LodOS" "Tüm ücretsiz limitler bitti. Bilgisayar 5 dakika içinde kapanacak." 2>/dev/null)
if [ "$a" = cancel ]; then echo "$(date '+%F %T') idle poweroff cancelled by user" >> $L; touch /mnt/SSD/LodOS/orch/NO_IDLE_POWEROFF; exit 0; fi
echo "$(date '+%F %T') IDLE POWEROFF" >> $L; cd /mnt/SSD/LodOS && git add -A orch/tasks ai.md 2>/dev/null; git commit -qm "runner: idle poweroff" 2>/dev/null
systemctl poweroff
