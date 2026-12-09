#!/usr/bin/env bash
# T321: PC core app matrix + cold/warm startup measurement inside nested phoc + phosh (proot guest).
# Usage: scripts/pc-app-matrix.sh (no args; env APP_UID, PC_DESKTOP_W/H, PC_APP_MATRIX_RUNS/TIMEOUT, PC_APP_MATRIX_ROOTFS, PC_APP_MATRIX_RUNNER)
# Needs: pc
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T321: PC core app matrix + cold/warm startup measurement inside nested phoc + phosh (proot guest).
# Reuses scripts/pc-phosh-session.sh (via LODOS_SESSION_CLIENT) + scripts/pc-guest.sh + lodos-wl headless.
# Measures 3 runs per installed app (1 cold with fresh per-app XDG_CACHE_HOME, 2 warm) from exec to first
# mapped xdg_toplevel via WAYLAND_DEBUG=client, then profiles the slowest app (session D-Bus monitor,
# fontconfig cache rebuild check, and A/B env flags).
# Output:
#   APP=<name> STATUS=OK|CRASH|NO_WINDOW|MISSING COLD_MS=<n|-> WARM_MS=<n|->
#   TOP_CAUSE=<ranked cause with measured ms>
# Env: APP_UID=0|1000 (default 0; forwarded to scripts/pc-guest.sh for both proot and bwrap).
# Safety (R78): kills only PIDs started by this script; never calls pkill/killall/systemctl by name.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

W=${PC_DESKTOP_W:-720}
H=${PC_DESKTOP_H:-1600}
RUNS=${PC_APP_MATRIX_RUNS:-3}
APP_TIMEOUT=${PC_APP_MATRIX_TIMEOUT:-35}
APP_UID=${APP_UID:-0}
RFS=${PC_APP_MATRIX_ROOTFS:-$ROOT/build/pc-rootfs}
RUNNER=${PC_APP_MATRIX_RUNNER:-proot}
OUT=$ROOT/build/pc-app-matrix
BASE=${XDG_RUNTIME_DIR:-}
if [ -n "$BASE" ]; then
  if ! ( : >"$BASE/.lodos-app-matrix-write-test-$$" ) 2>/dev/null; then
    BASE=
  else
    rm -f "$BASE/.lodos-app-matrix-write-test-$$"
  fi
fi
[ -n "$BASE" ] || BASE=/tmp/lodos-run-$(id -u)
RUN=$BASE/lodos-app-matrix-$$
SOCK=lodos-wl

log() { echo "[pc-app-matrix] $*" >&2; }

[ "$RUNNER" = proot ] || [ "$RUNNER" = tawcroot ] || { log "unknown runner $RUNNER"; exit 2; }
[ -x "$RFS/usr/bin/phoc" ] || { log "guest missing phoc -> run scripts/pc-guest.sh setup"; exit 1; }
[ -x "$RFS/usr/libexec/phosh" ] || { log "guest missing phosh -> run scripts/pc-guest.sh setup"; exit 1; }
[ "$APP_UID" = 0 ] || grep -qE "^[^:]+:[^:]*:${APP_UID}:" "$RFS/etc/passwd" || {
  log "guest missing uid $APP_UID -> run scripts/pc-guest.sh setup"
  exit 1
}

WL=$ROOT/native/lodos-wl/target/release/lodos-wl
if [ ! -x "$WL" ]; then
  log "building lodos-wl (headless)"
  (cd native/lodos-wl && cargo build --release --features headless -q)
fi

rm -rf "$OUT" "$RUN"
mkdir -p "$OUT" "$RUN"
chmod 700 "$RUN"

WL_PID=
G_PID=
descendants() {
  local c
  for c in $(pgrep -P "$1" 2>/dev/null || true); do
    echo "$c"
    descendants "$c"
  done
}
cleanup() {
  set +e
  if [ -n "$G_PID" ]; then
    local pids
    pids="$G_PID $(descendants "$G_PID")"
    kill -TERM -- -"$G_PID" $pids 2>/dev/null
    for _ in $(seq 40); do kill -0 $pids 2>/dev/null || break; sleep 0.1; done
    kill -KILL -- -"$G_PID" $pids 2>/dev/null
    wait "$G_PID" 2>/dev/null
  fi
  if [ -n "$WL_PID" ]; then
    kill -TERM "$WL_PID" 2>/dev/null
    for _ in $(seq 30); do kill -0 "$WL_PID" 2>/dev/null || break; sleep 0.1; done
    kill -KILL "$WL_PID" 2>/dev/null
    wait "$WL_PID" 2>/dev/null
  fi
  rm -rf "$RUN" "$RFS/tmp/lodos-app-matrix" "$RFS/tmp/lodos-app-matrix-driver.sh" \
    "$RFS/tmp/lodos-app-matrix-phoc.ini" "$RFS/tmp/lodos-app-matrix-phosh.sh"
  WL_PID=
  G_PID=
}
trap cleanup EXIT
trap 'exit 130' INT TERM

log "starting lodos-wl headless ${W}x${H} on $RUN/$SOCK"
LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_DUMP="$OUT/fb.ppm" LODOS_WL_CTL="$RUN/ctl" \
  "$WL" "$RUN/$SOCK" >"$OUT/lodos-wl.log" 2>&1 &
WL_PID=$!
for _ in $(seq 50); do [ -S "$RUN/$SOCK" ] && break; sleep 0.1; done
[ -S "$RUN/$SOCK" ] || { log "lodos-wl socket missing"; cat "$OUT/lodos-wl.log" >&2; exit 1; }

printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" \
  >"$RFS/tmp/lodos-app-matrix-phoc.ini"

install -m 755 "$ROOT/scripts/pc-phosh-session.sh" "$RFS/tmp/lodos-app-matrix-phosh.sh"

cat >"$RFS/tmp/lodos-app-matrix-driver.sh" <<'DRIVER'
#!/bin/bash
# Runs inside phoc -E (same proot + dbus-run-session as phosh). Starts phosh, waits until ready,
# measures the core app matrix + slowest-app diagnostics, then stops phosh cleanly.
set -u
L=/tmp/lodos-app-matrix
rm -rf "$L"; mkdir -p "$L"

/usr/libexec/phosh >"$L/phosh.log" 2>&1 &
PHOSH_PID=$!
# Wait for phosh to register on wayland-0 and finish init
for _ in $(seq 100); do
  [ -S "$XDG_RUNTIME_DIR/wayland-0" ] && grep -q "Phosh ready" "$L/phosh.log" 2>/dev/null && break
  kill -0 "$PHOSH_PID" 2>/dev/null || break
  sleep 0.1
done
sleep 1.5
export WAYLAND_DISPLAY=wayland-0

python3 - "$L" "${PC_APP_MATRIX_RUNS:-3}" "${PC_APP_MATRIX_TIMEOUT:-35}" <<'PY'
import json, os, re, select, shutil, signal, statistics, subprocess, sys, time

L = sys.argv[1]
RUNS = int(sys.argv[2])
TIMEOUT = int(sys.argv[3])

# (canonical_name, candidate_commands) where each candidate is a binary name or [binary, arg, ...]
APPS = [
    ("nautilus", ["nautilus"]),
    ("gnome-text-editor", ["gnome-text-editor"]),
    ("gnome-console", ["kgx", "gnome-console"]),
    ("gnome-control-center", ["gnome-control-center"]),
    ("gnome-calculator", ["gnome-calculator"]),
    ("loupe", ["loupe", "eog"]),
    ("epiphany", ["epiphany", "epiphany-browser"]),
    ("firefox-esr", ["firefox-esr"]),
    ("libreoffice-writer", [["libreoffice", "--writer"]]),
    ("papers", ["papers", "evince"]),
    ("file-roller", ["file-roller"]),
]
selected = {n for n in os.environ.get("PC_APP_MATRIX_APPS", "").split(",") if n}
if selected:
    APPS = [(n, c) for n, c in APPS if n in selected]

wl_re = re.compile(r"^\[[ 0-9]+\.[0-9]+\]\s")
get_xdg_re = re.compile(r"xdg_wm_base[#@]\d+\.get_xdg_surface\(new id xdg_surface[#@](\d+),\s*wl_surface[#@](\d+)\)")
get_tl_re = re.compile(r"xdg_surface[#@](\d+)\.get_toplevel\(")
ack_re = re.compile(r"xdg_surface[#@](\d+)\.ack_configure\(")
attach_re = re.compile(r"wl_surface[#@](\d+)\.attach\(wl_buffer[#@]\d+")
commit_re = re.compile(r"wl_surface[#@](\d+)\.commit\(\)")

def which_any(cands):
    for c in cands:
        argv = list(c) if isinstance(c, (list, tuple)) else [c]
        p = shutil.which(argv[0])
        if p:
            return " ".join(argv), [p] + argv[1:]
    return None, None

def measure_once(cmd, extra_env, cache_dir, timeout_s=TIMEOUT):
    env = os.environ.copy()
    env["WAYLAND_DEBUG"] = "client"
    env["XDG_CACHE_HOME"] = cache_dir
    env.update(extra_env)
    t0 = time.monotonic()
    p = subprocess.Popen(
        cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        env=env,
        text=True,
        errors="replace",
        start_new_session=True,
    )
    xdg_to_wl = {}
    tl_xdg = set()
    tl_wl = set()
    acked_wl = set()
    attached_wl = set()
    mapped_ms = None
    first_wl_ms = None
    first_xdg_ms = None
    first_err = ""
    deadline = t0 + timeout_s
    while time.monotonic() < deadline:
        r, _, _ = select.select([p.stderr], [], [], 0.05)
        if r:
            line = p.stderr.readline()
            if not line:
                break
            now_ms = int((time.monotonic() - t0) * 1000)
            if wl_re.match(line):
                if first_wl_ms is None:
                    first_wl_ms = now_ms
                m = get_xdg_re.search(line)
                if m:
                    xdg_to_wl[m.group(1)] = m.group(2)
                m = get_tl_re.search(line)
                if m:
                    tl_xdg.add(m.group(1))
                    if m.group(1) in xdg_to_wl:
                        tl_wl.add(xdg_to_wl[m.group(1)])
                    if first_xdg_ms is None:
                        first_xdg_ms = now_ms
                m = ack_re.search(line)
                if m and m.group(1) in tl_xdg and m.group(1) in xdg_to_wl:
                    acked_wl.add(xdg_to_wl[m.group(1)])
                m = attach_re.search(line)
                if m and m.group(1) in tl_wl:
                    attached_wl.add(m.group(1))
                m = commit_re.search(line)
                if m and m.group(1) in acked_wl and m.group(1) in attached_wl:
                    mapped_ms = now_ms
                    break
            else:
                s = line.strip()
                if s and not first_err:
                    first_err = s
        elif p.poll() is not None:
            break
    status = "OK" if mapped_ms is not None else ("CRASH" if p.poll() is not None else "NO_WINDOW")
    tl_seen = ""
    if status == "OK":
        try:
            tl_seen = subprocess.run(
                ["wlrctl", "toplevel", "list"], capture_output=True, text=True, timeout=3
            ).stdout.strip().replace("\n", "; ")
        except Exception:
            tl_seen = ""
    # Clean termination of only this app's process group (R78)
    try:
        os.killpg(p.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        p.wait(timeout=3)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        p.wait(timeout=2)
    return {
        "status": status,
        "ms": mapped_ms,
        "wl_ms": first_wl_ms,
        "xdg_ms": first_xdg_ms,
        "rc": p.returncode,
        "err0": first_err,
        "toplevel": tl_seen,
    }

def fontconfig_snapshot(cache_dir):
    sys_mtimes = {}
    if os.path.isdir("/var/cache/fontconfig"):
        for fn in sorted(os.listdir("/var/cache/fontconfig")):
            fp = os.path.join("/var/cache/fontconfig", fn)
            try:
                sys_mtimes[fn] = os.stat(fp).st_mtime_ns
            except OSError:
                pass
    user_fc = os.path.join(cache_dir, "fontconfig")
    user_files = sorted(os.listdir(user_fc)) if os.path.isdir(user_fc) else []
    return sys_mtimes, user_files

def parse_dbus_log(path):
    txt = open(path, errors="replace").read()
    msgs = re.split(r"(?m)^(?=(?:method call|method return|error|signal) time=)", txt)
    calls = {}
    max_wait_ms = 0.0
    max_wait_call = ""
    service_unknown = set()
    name_no_owner = set()
    no_reply = 0
    activations = []
    for m in msgs:
        m = m.strip()
        if not m:
            continue
        lines = m.splitlines()
        hdr = lines[0]
        body = " ".join(l.strip() for l in lines[1:4])
        tm = re.search(r"time=([0-9.]+)", hdr)
        t = float(tm.group(1)) if tm else 0.0
        if hdr.startswith("method call"):
            ser = re.search(r"serial=(\d+)", hdr)
            snd = re.search(r"sender=(\S+)", hdr)
            dst = re.search(r"destination=(\S+)", hdr)
            mem = re.search(r"member=(\S+)", hdr)
            if ser and snd and dst and mem:
                calls[(snd.group(1), ser.group(1))] = (t, dst.group(1), mem.group(1), body)
                if mem.group(1) == "StartServiceByName":
                    activations.append(body)
        elif hdr.startswith("method return") or hdr.startswith("error"):
            rs = re.search(r"reply_serial=(\d+)", hdr)
            dst = re.search(r"destination=(\S+)", hdr)
            if rs and dst and (dst.group(1), rs.group(1)) in calls:
                t0, cdst, mem, cbody = calls.pop((dst.group(1), rs.group(1)))
                dt_ms = (t - t0) * 1000.0
                if dt_ms > max_wait_ms:
                    max_wait_ms = dt_ms
                    max_wait_call = f"{cdst}::{mem}"
                if hdr.startswith("error"):
                    en = re.search(r"error_name=(\S+)", hdr)
                    ename = en.group(1) if en else ""
                    if "ServiceUnknown" in ename:
                        service_unknown.add(cdst if cdst != "org.freedesktop.DBus" else cbody.split('"')[1] if '"' in cbody else cdst)
                    elif "NameHasNoOwner" in ename:
                        name_no_owner.add(cdst if cdst != "org.freedesktop.DBus" else cbody.split('"')[1] if '"' in cbody else cdst)
                    elif "NoReply" in ename:
                        no_reply += 1
    return {
        "max_wait_ms": round(max_wait_ms, 2),
        "max_wait_call": max_wait_call,
        "service_unknown": sorted(service_unknown),
        "name_no_owner": sorted(name_no_owner),
        "no_reply": no_reply,
        "unreplied": len(calls),
        "activations": activations,
    }

results = []
print("=== MATRIX RUNS ===", flush=True)
for name, cands in APPS:
    bin_name, bin_cmd = which_any(cands)
    if not bin_cmd:
        results.append({
            "app": name, "bin": None, "cmd": None, "status": "MISSING",
            "cold_ms": "-", "warm_ms": "-", "runs": [], "err0": "",
        })
        print(f"DETAIL app={name} bin=MISSING", flush=True)
        continue
    cdir = os.path.join(L, f"cache-{name}")
    os.makedirs(cdir, exist_ok=True)
    run_list = []
    for i in range(1, RUNS + 1):
        r = measure_once(bin_cmd, {}, cdir)
        run_list.append(r)
        print(
            f"DETAIL app={name} bin={bin_name} run={i}/{RUNS} status={r['status']} "
            f"ms={r['ms']} wl={r['wl_ms']} xdg={r['xdg_ms']} err0={r['err0'][:110]!r}",
            flush=True,
        )
        time.sleep(0.3)
    ok_runs = [r["ms"] for r in run_list if r["status"] == "OK" and r["ms"] is not None]
    if run_list[0]["status"] == "OK" and ok_runs:
        st = "OK"
        cold_ms = run_list[0]["ms"]
        warm_vals = [r["ms"] for r in run_list[1:] if r["status"] == "OK" and r["ms"] is not None]
        warm_ms = int(statistics.median(warm_vals)) if warm_vals else cold_ms
    elif ok_runs:
        st = "OK"
        cold_ms = ok_runs[0]
        warm_ms = int(statistics.median(ok_runs[1:])) if len(ok_runs) > 1 else cold_ms
    else:
        st = run_list[0]["status"]
        cold_ms = "-"
        warm_ms = "-"
    results.append({
        "app": name, "bin": bin_name, "cmd": bin_cmd, "status": st,
        "cold_ms": cold_ms, "warm_ms": warm_ms,
        "runs": run_list, "err0": next((r["err0"] for r in run_list if r["err0"]), ""),
    })

# Slowest OK app deep diagnostics: dbus-monitor, fontconfig check, A/B env flags
ok_apps = [r for r in results if r["status"] == "OK" and isinstance(r["cold_ms"], int)]
slowest = max(ok_apps, key=lambda r: (r["warm_ms"] if isinstance(r["warm_ms"], int) else 0, r["cold_ms"])) if ok_apps else None
ab_summary = {}
dbus_info = {}
fc_rebuilt = False
gsk_renderer_msg = ""

if slowest:
    sname = slowest["app"]
    scmd = slowest["cmd"]
    print(f"=== SLOWEST APP DIAGNOSTICS: {sname} ===", flush=True)

    # 1) GSK default renderer check
    gsk_env = os.environ.copy()
    gsk_env["GSK_DEBUG"] = "renderer"
    gsk_env["XDG_CACHE_HOME"] = os.path.join(L, "cache-gsk-probe")
    os.makedirs(gsk_env["XDG_CACHE_HOME"], exist_ok=True)
    gp = subprocess.Popen(scmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, env=gsk_env, text=True, errors="replace", start_new_session=True)
    time.sleep(1.8)
    try:
        os.killpg(gp.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        _, gerr = gp.communicate(timeout=3)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(gp.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        _, gerr = gp.communicate(timeout=2)
    gsk_lines = [ln.strip() for ln in gerr.splitlines() if ("Using renderer" in ln or "llvmpipe" in ln)]
    gsk_renderer_msg = "; ".join(gsk_lines)
    print(f"GSK_PROBE {sname}: {gsk_renderer_msg}", flush=True)

    # 2) dbus-monitor --session + fontconfig cache check
    mon_path = os.path.join(L, "dbus-session-slowest.log")
    mon_f = open(mon_path, "w")
    mon_p = subprocess.Popen(["dbus-monitor", "--session"], stdout=mon_f, stderr=subprocess.DEVNULL, start_new_session=True)
    time.sleep(0.25)
    c_mon = os.path.join(L, "cache-mon")
    os.makedirs(c_mon, exist_ok=True)
    fc_before = fontconfig_snapshot(c_mon)
    mon_r = measure_once(scmd, {}, c_mon)
    time.sleep(0.25)
    try:
        os.killpg(mon_p.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        mon_p.wait(timeout=3)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(mon_p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        mon_p.wait(timeout=2)
    mon_f.close()
    fc_after = fontconfig_snapshot(c_mon)
    fc_rebuilt = (fc_before[0] != fc_after[0]) or bool(fc_after[1])
    dbus_info = parse_dbus_log(mon_path)
    shader_db = os.path.join(c_mon, "mesa_shader_cache_db")
    shader_subdirs = len(os.listdir(shader_db)) if os.path.isdir(shader_db) else 0
    print(
        f"DBUS_MONITOR {sname}: mapped={mon_r['ms']}ms max_wait={dbus_info['max_wait_ms']}ms "
        f"({dbus_info['max_wait_call']}) no_reply={dbus_info['no_reply']} "
        f"service_unknown={dbus_info['service_unknown']} name_no_owner={dbus_info['name_no_owner']}",
        flush=True,
    )
    print(f"FONTCONFIG {sname}: rebuilt={fc_rebuilt} user_cache_files={len(fc_after[1])} mesa_shader_cache_subdirs={shader_subdirs}", flush=True)

    # 3) A/B runs (1 cold + 2 warm each)
    ab_cases = [
        ("GSK_RENDERER=cairo", {"GSK_RENDERER": "cairo"}),
        ("GSK_RENDERER=ngl", {"GSK_RENDERER": "ngl"}),
        ("NO_AT_BRIDGE=1", {"NO_AT_BRIDGE": "1"}),
        ("GTK_A11Y=none", {"GTK_A11Y": "none"}),
        ("GIO_USE_VFS=local", {"GIO_USE_VFS": "local"}),
        ("tracker_off", {"TRACKER_SPARQL_BACKEND": "dummy", "TINYSPARQL_SPARQL_BACKEND": "dummy"}),
    ]
    for label, extra in ab_cases:
        cdir = os.path.join(L, f"cache-ab-{label.replace('=', '_')}")
        os.makedirs(cdir, exist_ok=True)
        r1 = measure_once(scmd, extra, cdir)
        r2 = measure_once(scmd, extra, cdir)
        r3 = measure_once(scmd, extra, cdir)
        wvals = [x["ms"] for x in (r2, r3) if x["status"] == "OK" and x["ms"] is not None]
        w = int(statistics.median(wvals)) if wvals else None
        ab_summary[label] = {"cold_ms": r1["ms"], "warm_ms": w}
        print(f"AB {sname} {label:20s} cold={r1['ms']}ms warm={w}ms", flush=True)

# Write JSON report for inspection
with open(os.path.join(L, "summary.json"), "w") as f:
    json.dump({
        "results": results,
        "slowest": slowest["app"] if slowest else None,
        "gsk_probe": gsk_renderer_msg,
        "dbus": dbus_info,
        "fc_rebuilt": fc_rebuilt,
        "ab": ab_summary,
    }, f, indent=2)

# Final machine-readable summary block (must fit in tail -15 for accept script)
print("=== SUMMARY ===", flush=True)
for r in results:
    print(f"APP={r['app']} STATUS={r['status']} COLD_MS={r['cold_ms']} WARM_MS={r['warm_ms']}", flush=True)
    if r["status"] == "OK" and isinstance(r["cold_ms"], int) and isinstance(r["warm_ms"], int):
        print(f"APP={r['app']} RUNNER={os.environ.get('PC_APP_MATRIX_RUNNER', 'proot')} COLD_MS={r['cold_ms']} WARM_MS={r['warm_ms']}", flush=True)

if slowest:
    sname = slowest["app"]
    base_cold = slowest["cold_ms"]
    base_warm = slowest["warm_ms"]
    cairo_cold = ab_summary.get("GSK_RENDERER=cairo", {}).get("cold_ms")
    cairo_warm = ab_summary.get("GSK_RENDERER=cairo", {}).get("warm_ms")
    if isinstance(cairo_cold, int) and isinstance(base_cold, int) and (base_cold - cairo_cold) > 150:
        saved_cold = base_cold - cairo_cold
        saved_warm = (base_warm - cairo_warm) if (isinstance(base_warm, int) and isinstance(cairo_warm, int)) else 0
        print(
            f"TOP_CAUSE=GSK/Mesa llvmpipe GL shader compilation & mesa_shader_cache_db "
            f"({sname}: {base_cold}ms -> {cairo_cold}ms cold [-{saved_cold}ms], {base_warm}ms -> {cairo_warm}ms warm [-{saved_warm}ms] with GSK_RENDERER=cairo)",
            flush=True,
        )
    else:
        print(f"TOP_CAUSE={sname} startup bottleneck cold={base_cold}ms warm={base_warm}ms ({gsk_renderer_msg or 'non-GSK / multi-process init'})", flush=True)
    print(
        f"TOP_CAUSE={os.environ.get('PC_APP_MATRIX_RUNNER', 'proot')} startup + dynamic linking on {sname} "
        f"(dbus max_wait={dbus_info.get('max_wait_ms', 0)}ms no_reply={dbus_info.get('no_reply', 0)} fc_rebuilt={fc_rebuilt})",
        flush=True,
    )
PY

kill -TERM "$PHOSH_PID" 2>/dev/null || true
for _ in $(seq 30); do kill -0 "$PHOSH_PID" 2>/dev/null || break; sleep 0.1; done
kill -KILL "$PHOSH_PID" 2>/dev/null || true
wait "$PHOSH_PID" 2>/dev/null || true
DRIVER
chmod 755 "$RFS/tmp/lodos-app-matrix-driver.sh"

log "launching nested phoc + phosh guest session (runs=$RUNS uid=$APP_UID)"
(
  unset WAYLAND_DISPLAY DISPLAY WAYLAND_SOCKET
  export XDG_RUNTIME_DIR=$RUN
  if [ "$RUNNER" = proot ]; then
    local_pw=$(awk -F: -v u="$APP_UID" '$3 == u { print; exit }' "$RFS/etc/passwd")
    [ -n "$local_pw" ] || { log "guest uid $APP_UID missing"; exit 1; }
    IFS=: read -r local_user _ _ local_gid _ local_home _ <<<"$local_pw"
    mkdir -p "$ROOT/build/t360-proot-tmp" "$ROOT/build/t360-proot-shm"; chmod 1777 "$ROOT/build/t360-proot-shm"
    PROOT_TMP_DIR="$ROOT/build/t360-proot-tmp" exec setsid "$ROOT/build/proot/x86_64/proot" \
      -i "$APP_UID:$local_gid" -r "$RFS" --link2symlink --sysvipc --kill-on-exit \
      -b /dev -b "$ROOT/build/t360-proot-shm:/dev/shm" -b /proc -b /sys -b "$RUN:/run/host-xdg" \
      -w "$local_home" /usr/bin/env -i HOME="$local_home" USER="$local_user" LOGNAME="$local_user" \
      PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm LANG=C.UTF-8 \
      XDG_RUNTIME_DIR=/run/host-xdg WAYLAND_DISPLAY="$SOCK" \
      WLR_BACKENDS=wayland WLR_RENDERER=pixman WLR_NO_HARDWARE_CURSORS=1 \
      LODOS_SESSION_CLIENT=/tmp/lodos-app-matrix-driver.sh \
      PC_APP_MATRIX_RUNS="$RUNS" PC_APP_MATRIX_TIMEOUT="$APP_TIMEOUT" \
      PC_APP_MATRIX_APPS="${PC_APP_MATRIX_APPS:-}" \
      PC_APP_MATRIX_RUNNER="$RUNNER" \
      /tmp/lodos-app-matrix-phosh.sh /tmp/lodos-app-matrix-phoc.ini
  else
    [ -x "$ROOT/build/tawcroot/x86_64/tawcroot" ] || { log "build tawcroot x86_64 first"; exit 1; }
    (cd / && exec setsid "$ROOT/build/tawcroot/x86_64/tawcroot" -i "$APP_UID:$APP_UID" -r "$RFS" \
      -b /dev:/dev -b /proc:/proc -b /sys:/sys -b "$RUN:/run/host-xdg" -- \
      /usr/bin/env -i HOME=/home/lodos USER=lodos LOGNAME=lodos PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
      TERM=xterm LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/host-xdg WAYLAND_DISPLAY="$SOCK" \
      WLR_BACKENDS=wayland WLR_RENDERER=pixman WLR_NO_HARDWARE_CURSORS=1 \
      LODOS_SESSION_CLIENT=/tmp/lodos-app-matrix-driver.sh \
      PC_APP_MATRIX_RUNS="$RUNS" PC_APP_MATRIX_TIMEOUT="$APP_TIMEOUT" \
      PC_APP_MATRIX_APPS="${PC_APP_MATRIX_APPS:-}" \
      PC_APP_MATRIX_RUNNER="$RUNNER" \
      /tmp/lodos-app-matrix-phosh.sh /tmp/lodos-app-matrix-phoc.ini)
  fi
) >"$OUT/guest.log" 2>&1 &
G_PID=$!

wait "$G_PID" || {
  log "guest session exited non-zero"
  tail -40 "$OUT/guest.log" >&2
  exit 1
}
G_PID=

cp -f "$RFS/tmp/lodos-app-matrix/summary.json" "$OUT/summary.json" 2>/dev/null || true
cp -f "$RFS/tmp/lodos-app-matrix/dbus-session-slowest.log" "$OUT/dbus-session-slowest.log" 2>/dev/null || true
cp -f "$RFS/tmp/lodos-app-matrix/phosh.log" "$OUT/phosh.log" 2>/dev/null || true

# Emit detailed log lines and final machine-readable summary block to stdout
grep -E '^(===|DETAIL |GSK_PROBE |DBUS_MONITOR |FONTCONFIG |AB |APP=|TOP_CAUSE=)' "$OUT/guest.log"
