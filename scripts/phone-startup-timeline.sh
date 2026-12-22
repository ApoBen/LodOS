#!/usr/bin/env bash
# Purpose: capture the phosh/LodOS session startup and first output presentation timeline.
# Usage: bash scripts/phone-startup-timeline.sh   (env: ANDROID_SERIAL; writes build/phone-startup-timeline/)
# Needs: phone
# T433: capture the phosh startup and first output presentation timeline.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
OUT="$ROOT/build/phone-startup-timeline"
mkdir -p "$OUT"

# Preserve the existing app/rootfs state. Starting the display activity with
# the session extra asks the normal service path to start/resume the desktop.
START_EPOCH=$("${ADB[@]}" shell date +%s.%3N | tr -d '\r')
START_CLOCK=$("${ADB[@]}" shell date -u +%H:%M:%S.%3N | tr -d '\r')
"${ADB[@]}" shell "run-as $PKG mv -f files/rootfs/tmp/lodos-desk/init.log files/rootfs/tmp/lodos-desk/init.log.1 2>/dev/null || true"
"${ADB[@]}" logcat -v epoch -T "${START_EPOCH%.*}" >"$OUT/logcat.txt" 2>&1 &
LOGCAT_PID=$!
trap 'kill "$LOGCAT_PID" 2>/dev/null || true; wait "$LOGCAT_PID" 2>/dev/null || true' EXIT
# Stop and relaunch only our app UID; retain its installed package and data.
"${ADB[@]}" shell am force-stop "$PKG"
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
sleep 1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
echo "T_SESSION_START=0"

# Collect device logcat and the guest init log for the full observation window.
sleep 40
kill "$LOGCAT_PID" 2>/dev/null || true
wait "$LOGCAT_PID" 2>/dev/null || true
trap - EXIT
"${ADB[@]}" shell run-as "$PKG" cat files/rootfs/tmp/lodos-desk/init.log 2>/dev/null | tr -d '\r' >"$OUT/init.log" || :

python3 - "$OUT" "$START_EPOCH" "$START_CLOCK" <<'PY'
import pathlib, re, sys
out=pathlib.Path(sys.argv[1]); start=float(sys.argv[2]); start_clock=sys.argv[3]
logcat=(out/'logcat.txt').read_text(errors='replace')
init=(out/'init.log').read_text(errors='replace')
alltext=logcat+'\n'+init
def entries(text, pat):
    result=[]
    for line in text.splitlines():
        m=re.search(pat,line)
        if m and float(m.group(1)) >= start: result.append((float(m.group(1)),line))
    return result
log_events=entries(logcat,r'^\s*(\d{10}\.\d+)')
ready_events=entries(init,r'^\[(\d{10}\.\d+)\]')
ready=next((round((t-start)*1000) for t,line in ready_events if 'started lodos-phosh.service' in line),-1)
first=None; presents=[]; frame_done=[]; overlay=None
def relative_clock(line):
    m=re.search(r'\b(\d{2}):(\d{2}):(\d{2})\.(\d{3})\b',line)
    if not m: return None
    h,mi,s,ms=map(int,m.groups()); sh,sm,ss,sms=map(int,re.split(r'[:.]',start_clock))
    delta=((h*3600+mi*60+s)-(sh*3600+sm*60+ss))*1000+ms-sms
    return delta if delta >= 0 else delta+86400000
for line in init.splitlines():
    if 'ZERO_COPY_PRESENT slot=' in line:
        t=relative_clock(line)
        if t is not None and t >= 0:
            presents.append(t)
            if first is None: first=t
for epoch,line in log_events:
    if 'FRAME_DONE_SENT count=' in line: frame_done.append(line)
    m=re.search(r'OVERLAY_HIDDEN_MS=(\d+)',line)
    if m: overlay=int(m.group(1))
count=sum(1 for t in presents if ready <= t <= ready+10000)
done_count=len(frame_done)
print('T_PHOSH_READY='+str(ready))
print('T_FIRST_PRESENT='+str(first if first is not None else -1))
print('PRESENTS_IN_10S_AFTER_READY='+str(count))
print('FRAME_DONE_SENT='+str(done_count))
print('OVERLAY_HIDDEN_MS='+str(overlay))
print('--- captured phoc/app evidence ---')
for epoch,line in log_events:
    if any(k in line for k in ('ZERO_COPY_PRESENT','eglDupNativeFenceFDANDROID','Timeout (3000ms)','FRAME_DONE_SENT','OVERLAY_HIDDEN')):
        print(line[-500:])
for line in init.splitlines():
    t=relative_clock(line)
    if t is not None and t >= 0 and any(k in line for k in ('phoc-layout-transaction-WARNING','ZERO_COPY_PRESENT','eglDupNativeFenceFDANDROID')):
        print(line[-500:])
PY
