#!/usr/bin/env bash
# PC side: while lodos.service is active and phone is attached, keep keeper.sh running on phone and refresh the work flag.
R=${R:-/mnt/SSD/LodOS}
D="adb"; K="$R/orch/phone/keeper.sh"
phone_work_active(){
  local root="${1:-$R}" f id
  for f in "$root/orch/state/running"/*; do
    [ -e "$f" ] || continue
    id=$(basename "$f")
    [ "$(sed -n 's/^needs_phone: *//p' "$root/orch/tasks/$id.md" 2>/dev/null | head -1)" = yes ] && return 0
  done
  return 1
}
quota_notify(){ # $1=name $2=state file $3=OFF file
  local f=/mnt/SSD/LodOS/orch/state/$2 n=/mnt/SSD/LodOS/orch/state/$2.notified
  if [ -f "$f" ] && [ ! -f "/mnt/SSD/LodOS/orch/$3" ] && [ "$(cat "$f")" != "$(cat "$n" 2>/dev/null)" ] && [ "$(date +%s)" -lt "$(cat "$f")" ]; then
    cat "$f" > "$n"
    notify-send -u critical -a LodOS "LodOS: $1 kotası bitti" "İş sıradaki uygulayıcıya geçti. Başka hesapla $1'e giriş yapınca: rm /mnt/SSD/LodOS/orch/state/$2" 2>/dev/null
    echo "$(date '+%F %T') NOTIFY $1 quota -> user" >> /mnt/SSD/LodOS/orch/logs/runner.log
    [ "$1" = codex ] && echo $(( $(date +%s) + ${SWITCH_WAIT:-10800} )) > /mnt/SSD/LodOS/orch/state/hold_shutdown_until
    bash /mnt/SSD/LodOS/orch/phone/push.sh "LodOS: $1 kotası bitti" "Termux'ta: codexdegis (PC 3 saat açık bekler)" &
  fi
}
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
while true; do
  quota_notify agy agy_limited_until AGY_OFF
  quota_notify codex codex_limited_until CODEX_OFF
  if $D get-state 2>/dev/null | grep -q device; then
    lvl=$($D shell dumpsys battery 2>/dev/null | sed -n 's/^ *level: *\([0-9]*\).*/\1/p' | head -1)
    bst=$($D shell dumpsys battery 2>/dev/null | sed -n 's/^ *status: *\([0-9]*\).*/\1/p' | head -1)
    # status 2=charging 5=full: on charger only act if critically low (still draining under load)
    lim=${LOW_BATT:-15}; { [ "$bst" = 2 ] || [ "$bst" = 5 ]; } && lim=${LOW_BATT_CHG:-5}
    if [ -n "$lvl" ] && [ "$lvl" -le "$lim" ] && systemctl --user is-active -q lodos.service; then
      L=$R/orch/logs/runner.log
      echo "$(date '+%F %T') PHONE BATTERY ${lvl}% -> lock phone, save, poweroff" >> $L
      $D shell 'rm -f /data/local/tmp/lodos/work; for p in $(pgrep -x keeper.sh); do kill $p; done' >/dev/null 2>&1
      sleep 12   # keeper restores brightness + closes black screen
      $D shell 'dumpsys power | grep -q mWakefulness=Awake && input keyevent 26' >/dev/null 2>&1
      systemctl --user stop lodos.service
      cd $R && bash orch/checklist.sh >/dev/null 2>&1
      git -C $R add -A >/dev/null 2>&1; git -C $R commit -qm "phone battery ${lvl}%: state saved before poweroff" >/dev/null 2>&1
      if [ ! -f $R/orch/NO_SHUTDOWN ]; then
        a=$(timeout 120 notify-send -u critical -w -A cancel=Iptal "LodOS" "Telefon pili %${lvl} (status ${bst}). 2 dk sonra PC kapanacak." 2>/dev/null)
        [ "$a" = cancel ] && { echo "$(date '+%F %T') poweroff cancelled by user" >> $L; exit 0; }
        systemctl poweroff
      fi
      exit 0
    fi
    if systemctl --user is-active -q lodos.service && phone_work_active "$R"; then
      $D shell 'mkdir -p /data/local/tmp/lodos && touch /data/local/tmp/lodos/work' >/dev/null 2>&1
      if ! $D shell 'p=$(cat /data/local/tmp/lodos/keeper.pid 2>/dev/null); [ -n "$p" ] && kill -0 $p 2>/dev/null' ; then
        $D push "$K" /data/local/tmp/lodos/keeper.sh >/dev/null 2>&1
        $D shell 'chmod 755 /data/local/tmp/lodos/keeper.sh; setsid nohup /data/local/tmp/lodos/keeper.sh >/dev/null 2>&1 < /dev/null &' >/dev/null 2>&1
      fi
    else
      # Work flag dropped: remove flag, stop keeper (triggers immediate restore), and ensure brightness/BlackActivity restored
      $D shell 'B=/data/local/tmp/lodos
        p=$(cat $B/keeper.pid 2>/dev/null)
        live=0; [ -n "$p" ] && kill -0 $p 2>/dev/null && live=1
        had=0; { [ -e $B/work ] || [ -e $B/saved ] || [ $live = 1 ]; } && had=1
        rm -f $B/work
        [ $live = 1 ] && { kill $p 2>/dev/null; sleep 1; }
        if [ -f $B/saved ]; then
          read br mode < $B/saved
          settings put system screen_brightness_mode "$mode"
          settings put system screen_brightness "$br"
          rm -f $B/saved
        fi
        [ $had = 1 ] && dumpsys activity activities | grep -q "mResumedActivity.*BlackActivity\|topResumedActivity.*BlackActivity" && input tap 5 5' >/dev/null 2>&1
    fi
  fi
  # tablet (2nd device, TABLET_SERIAL): same keeper (dim during work); batt<=TABLET_LOW_BATT -> power off TABLET only, never the PC
  [ -f /mnt/SSD/LodOS/orch/local/env ] && . /mnt/SSD/LodOS/orch/local/env
  if [ -n "${TABLET_SERIAL:-}" ] && adb -s "$TABLET_SERIAL" get-state 2>/dev/null | grep -q device; then
    TD="adb -s $TABLET_SERIAL"
    tl=$($TD shell dumpsys battery 2>/dev/null | sed -n 's/^ *level: *\([0-9]*\).*/\1/p' | head -1)
    if [ -n "$tl" ] && [ "$tl" -le "${TABLET_LOW_BATT:-10}" ]; then
      echo "$(date '+%F %T') TABLET BATTERY ${tl}% -> tablet poweroff (PC keeps running)" >> /mnt/SSD/LodOS/orch/logs/runner.log
      $TD shell 'rm -f /data/local/tmp/lodos/work; for p in $(pgrep -x keeper.sh); do kill $p; done' >/dev/null 2>&1
      sleep 12
      notify-send -u critical -a LodOS "LodOS: tablet pili %${tl}" "Tablet kapatıldı, PC çalışmaya devam ediyor." 2>/dev/null
      bash /mnt/SSD/LodOS/orch/phone/push.sh "LodOS: tablet pili %${tl}" "Tablet kapatıldı, PC devam ediyor." &
      $TD reboot -p >/dev/null 2>&1
    elif systemctl --user is-active -q lodos.service; then
      $TD shell 'mkdir -p /data/local/tmp/lodos && touch /data/local/tmp/lodos/work' >/dev/null 2>&1
      if ! $TD shell 'p=$(cat /data/local/tmp/lodos/keeper.pid 2>/dev/null); [ -n "$p" ] && kill -0 $p 2>/dev/null' ; then
        $TD push "$K" /data/local/tmp/lodos/keeper.sh >/dev/null 2>&1
        $TD shell 'chmod 755 /data/local/tmp/lodos/keeper.sh; setsid nohup /data/local/tmp/lodos/keeper.sh >/dev/null 2>&1 < /dev/null &' >/dev/null 2>&1
      fi
    else
      $TD shell 'rm -f /data/local/tmp/lodos/work' >/dev/null 2>&1
    fi
  fi
  sleep 60
done
fi
