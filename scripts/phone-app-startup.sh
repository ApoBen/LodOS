#!/usr/bin/env bash
# Measure app process start to first committed Wayland toplevel in phone guest.
# Usage: phone-app-startup.sh [no args]
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# T320: measure app process start to first committed Wayland toplevel in the phone guest.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
OUT="$ROOT/build/phone-app-startup"
mkdir -p "$OUT"
"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/phoc" || { echo 'PHONE_GUEST_MISSING=1; run scripts/phone-app-desktop-test.sh first'; exit 1; }
psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
if ! grep -qE '(^|/)phosh([[:space:]]|$)' <<<"$psout"; then
  "${ADB[@]}" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null
  ready=0
  for _ in $(seq 1 120); do
    psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
    grep -qE '(^|/)phosh([[:space:]]|$)' <<<"$psout" && { ready=1; break; }
    sleep 1
  done
  [ "$ready" = 1 ] || { echo 'PHONE_DESKTOP_NOT_READY=1'; exit 1; }
fi
pkgdump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$pkgdump" | head -1)
if [ -z "$nlib" ]; then code=$(sed -n 's/.*codePath=//p' <<<"$pkgdump" | head -1); nlib="$code/lib"; fi
export T320_NATIVE="$nlib/arm64"
python3 - "$OUT" "${ADB[*]}" <<'PY'
import os,re,select,shlex,signal,subprocess,sys,time,ast
out,adb_line=sys.argv[1:]; adb=shlex.split(adb_line); pkg='org.lodos.app'; native=os.environ['T320_NATIVE']
apps=[('nautilus','/usr/bin/nautilus'),('gnome-text-editor','/usr/bin/gnome-text-editor'),('gnome-calculator','/usr/bin/gnome-calculator'),('gnome-control-center','/usr/bin/gnome-control-center')]
# Check optional applications without interpreting locale-dependent command errors.
check="for p in nautilus gnome-text-editor gnome-calculator gnome-control-center; do test -x files/rootfs/usr/bin/$p && echo $p; done"
installed=subprocess.run(adb+['shell','run-as',pkg,'sh','-c',shlex.quote(check)],capture_output=True,text=True).stdout.split()
apps=[a for a in apps if a[0] in installed]
if not apps: print('NO_INSTALLED_APPS=1'); sys.exit(1)
print('INSTALLED='+' '.join(n for n,_ in apps))
# Get rootfs font cache warm-up and diagnostics using the app's bundled proot.
base="/data/user/0/org.lodos.app"; root=base+'/files/rootfs'; run=base+'/files/run'; shm=base+'/files/shm'; proot_tmp=base+'/cache/proot-tmp'
checks={'base':{},'cairo':{'GSK_RENDERER':'cairo'},'ngl':{'GSK_RENDERER':'ngl'},'a11y_off':{'GTK_A11Y':'none','NO_AT_BRIDGE':'1'},'gio_local':{'GIO_USE_VFS':'local'},'tracker_off':{'TRACKER_DISABLE':'1'},'no_portals':{'GDK_DEBUG':'no-portals','GTK_USE_PORTAL':'0'}}
pat_xdg=re.compile(r'xdg_wm_base[#@]\d+\.get_xdg_surface\(new id xdg_surface[#@](\d+),\s*wl_surface[#@](\d+)')
pat_tl=re.compile(r'xdg_surface[#@](\d+)\.get_toplevel\('); pat_ack=re.compile(r'xdg_surface[#@](\d+)\.ack_configure\(')
pat_attach=re.compile(r'wl_surface[#@](\d+)\.attach\(wl_buffer[#@]\d+'); pat_commit=re.compile(r'wl_surface[#@](\d+)\.commit\(')

def q(s): return shlex.quote(s)
def remote_cmd(app,env,cache,monitor=False):
    cmd=[native+'/libproot.so','-0','-r',root,'--link2symlink','--sysvipc','--kill-on-exit','-b','/dev','-b',shm+':/dev/shm','-b','/proc','-b','/sys','-b',run+':/run/lodos','-w','/root','/usr/bin/env','-i']
    values={'HOME':'/root','PATH':'/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin','XDG_RUNTIME_DIR':'/run/lodos','WAYLAND_DISPLAY':'wayland-0','DBUS_SESSION_BUS_ADDRESS':'unix:path=/run/lodos/session_bus','WAYLAND_DEBUG':'client','XDG_CACHE_HOME':cache,'GSETTINGS_BACKEND':'memory','GDK_BACKEND':'wayland','G_APPLICATION_NON_UNIQUE':'1'}
    values.update(env); cmd += [k+'='+v for k,v in values.items()]
    appcmd=[app]
    if app.endswith('/nautilus'): appcmd += ['--new-window']
    if monitor:
        wrapper='dbus-monitor --session > /tmp/T320-dbus.log 2>&1 & mon=$!; "$@"; rc=$?; kill "$mon" 2>/dev/null || true; wait "$mon" 2>/dev/null || true; exit "$rc"'
        cmd += ['/bin/sh','-c',wrapper,'T320']+appcmd
    else: cmd += appcmd
    # timeout runs in the Android toybox shell; 30s cap lets proot --kill-on-exit reap only this run.
    return 'PROOT_TMP_DIR='+q(proot_tmp)+' PROOT_LOADER='+q(native+'/libproot_loader.so')+' timeout 32 '+ ' '.join(q(x) for x in cmd)

def measure(app,env,cache,monitor=False):
    comm=app.rsplit('/',1)[-1]
    before=subprocess.run(adb+['shell','ps','-A','-o','PID,NAME'],capture_output=True,text=True).stdout
    before_pids={line.split()[0] for line in before.splitlines() if len(line.split())>1 and line.split()[1]==comm}
    remote=remote_cmd(app,env,cache,monitor); p=subprocess.Popen(adb+['shell','run-as',pkg,'sh','-c',shlex.quote(remote)],stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,text=True,errors='replace',bufsize=1)
    t0=time.monotonic(); xdg={}; tops=set(); ack=set(); attached=set(); mapped=None; lines=[]; deadline=t0+35
    while time.monotonic()<deadline:
        ready,_,_=select.select([p.stderr],[],[],.1)
        if ready:
            line=p.stderr.readline()
            if not line: break
            lines.append(line)
            m=pat_xdg.search(line)
            if m: xdg[m.group(1)]=m.group(2)
            m=pat_tl.search(line)
            if m: tops.add(m.group(1))
            m=pat_ack.search(line)
            if m and m.group(1) in tops and m.group(1) in xdg: ack.add(xdg[m.group(1)])
            m=pat_attach.search(line)
            if m: attached.add(m.group(1))
            m=pat_commit.search(line)
            if m and m.group(1) in ack and m.group(1) in attached:
                mapped=round((time.monotonic()-t0)*1000); break
        elif p.poll() is not None: break
    # Closing the adb pipe ends this one-shot proot. No global process-name kills are used.
    if p.poll() is None:
        p.send_signal(signal.SIGTERM)
    try: p.wait(timeout=2)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
    # Each app PID absent before this invocation was created by this measurement. Stop
    # only those exact app PIDs so a singleton cannot absorb later warm/A-B launches.
    after=subprocess.run(adb+['shell','ps','-A','-o','PID,NAME'],capture_output=True,text=True).stdout
    own=[line.split()[0] for line in after.splitlines() if len(line.split())>1 and line.split()[1]==comm and line.split()[0] not in before_pids]
    if own:
        subprocess.run(adb+['shell','run-as',pkg,'kill','-TERM']+own,capture_output=True,text=True)
    time.sleep(.25)
    return mapped, ''.join(lines)[-1200:]

# The complete cold/warm cycle is repeated with a clean app cache per app.
fc_remote='PROOT_TMP_DIR='+q(proot_tmp)+' PROOT_LOADER='+q(native+'/libproot_loader.so')+' '+' '.join(q(x) for x in [native+'/libproot.so','-0','-r',root,'--link2symlink','-b','/dev','-b','/proc','-b','/sys','-w','/root','/usr/bin/env','-i','HOME=/root','PATH=/usr/bin:/bin','fc-cache','-f'])
rows={}
for name,binary in apps:
    cache='/root/.cache/T320-'+name; cache_host=root+'/root/.cache/T320-'+name
    subprocess.run(adb+['shell','run-as',pkg,'rm','-rf',cache_host],check=True)
    subprocess.run(adb+['shell','run-as',pkg,'mkdir','-p',cache_host],check=True)
    cold,diag=measure(binary,{},cache); warm,diag2=measure(binary,{},cache)
    vals={'cold':cold,'warm':warm}
    fc=subprocess.run(adb+['shell','run-as',pkg,'sh','-c',shlex.quote(fc_remote)],capture_output=True,text=True,timeout=90)
    print('FC_CACHE_'+name+'_RC='+str(fc.returncode))
    vals['font_cache']=measure(binary,{},cache)[0]
    for variant,env in checks.items():
        if variant=='base': continue
        vals[variant]=measure(binary,env,cache)[0]
    rows[name]=vals
    open(os.path.join(out,name+'.wayland.log'),'w').write(diag+diag2)
    print('RAW_APP='+name+' '+repr(vals))
# Source-level/device diagnostics: package availability and guest data only.
probe="for x in dbus-monitor strace fc-cache; do command -v $x || true; done; printf 'GSK_RENDERER='; printf '%s\\n' \"${GSK_RENDERER:-unset}\"; printf 'FONT_CACHE_FILES='; find /var/cache/fontconfig /root/.cache/fontconfig -type f 2>/dev/null | wc -l; printf 'GVFS='; test -x /usr/libexec/gvfsd && echo installed || echo absent; printf 'TRACKER='; command -v tracker3 >/dev/null && echo installed || echo absent"
pr_remote='PROOT_TMP_DIR='+q(proot_tmp)+' PROOT_LOADER='+q(native+'/libproot_loader.so')+' '+' '.join(q(x) for x in [native+'/libproot.so','-0','-r',root,'--link2symlink','-b','/dev','-b','/proc','-b','/sys','-w','/root','/usr/bin/env','-i','HOME=/root','PATH=/usr/bin:/bin','/bin/sh','-c',probe])
pr=subprocess.run(adb+['shell','run-as',pkg,'sh','-c',shlex.quote(pr_remote)],capture_output=True,text=True,timeout=60)
open(os.path.join(out,'diagnostics.txt'),'w').write(pr.stdout+pr.stderr)
# Profile D-Bus for two runs of the slowest app, selected by baseline cold+warm latency.
slow=max(rows,key=lambda n:(rows[n]['cold'] or 0)+(rows[n]['warm'] or 0)); slow_bin=dict(apps)[slow]
slow_cache='/root/.cache/T320-'+slow; slow_host=root+'/root/.cache/T320-'+slow
subprocess.run(adb+['shell','run-as',pkg,'rm','-rf',slow_host],check=True)
subprocess.run(adb+['shell','run-as',pkg,'mkdir','-p',slow_host],check=True)
monitor_ms=[]
for _ in range(2):
    monitor_ms.append(measure(slow_bin,{},slow_cache,True)[0])
    db=subprocess.run(adb+['shell','run-as',pkg,'cat',root+'/tmp/T320-dbus.log'],capture_output=True,text=True)
    with open(os.path.join(out,'dbus-'+slow+'.log'),'a') as f: f.write(db.stdout+db.stderr+'\n')
open(os.path.join(out,'slow-app-profile.txt'),'w').write(f'APP={slow} COLD_MONITOR_MS={monitor_ms[0]} WARM_MONITOR_MS={monitor_ms[1]}\n')
# Output canonical contract and per-app A/B values.
for name,v in rows.items(): print(f"APP={name} COLD_MS={v['cold'] or 0} WARM_MS={v['warm'] or 0}")
for name,v in rows.items(): print('AB='+name+' '+' '.join(k+'='+str(v[k] if v[k] is not None else 'NA') for k in v if k not in ('cold','warm')))
# Rank measured causes with observed A/B reductions.
causes=[]
for name,v in rows.items():
    for key,label in [('cairo','GSK renderer cairo'),('ngl','GSK renderer ngl'),('a11y_off','GTK accessibility bridge disabled'),('gio_local','local GIO VFS'),('tracker_off','Tracker disabled'),('font_cache','prebuilt font cache')]:
        if v['warm'] is not None and v[key] is not None: causes.append((v['warm']-v[key],name,label))
causes.sort(reverse=True)
if causes and causes[0][0]>0: top=f"{causes[0][2]} reduced {causes[0][1]} warm startup by {causes[0][0]} ms (phone measurement)"
else: top='No tested environment change improved warm mapped-window time; inspect D-Bus and syscall diagnostics before choosing a fix.'
print('TOP_CAUSE='+top)
open(os.path.join(out,'results.txt'),'w').write(repr(rows)+'\nTOP_CAUSE='+top+'\n')
PY
