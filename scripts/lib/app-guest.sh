# App-rootfs guest shell (same binds as the session). Source it; then: app_guest "<cmd>"  (env GT=timeout s)
source orch/env.sh >/dev/null 2>&1; ADB=(adb); PKG=org.lodos.app
pkgdump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$pkgdump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$pkgdump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG
rfs=$base/files/rootfs
shm=$base/files/shm
run=$base/files/run
display=$base/files/display
gpu=$base/files/gpu/panvk
tawcroot="$nlib/libtawcroot.so"

# Same binds the session itself uses (GuestLaunch.buildArgv), so the apps see the
# same GPU driver, display dir and sockets as the ones phosh launches.
app_guest() {
  local b64
  b64=$(printf '%s' "$1" | base64 -w0)
  timeout ${GT:-120} "${ADB[@]}" shell "run-as $PKG sh -c \"mkdir -p $shm; exec $tawcroot -i 1000:1000 -r $rfs -b /dev:/dev -b $shm:/dev/shm -b /proc:/proc -b /sys:/sys -b $run:/run/lodos -b $display:/run/lodos-host -b $gpu:/opt/lodos-gpu/panvk -- /usr/bin/env -i HOME=/home/lodos USER=lodos LOGNAME=lodos HOSTNAME=lodos PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm-256color LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/lodos/sysbus-private FLATPAK_BWRAP=/usr/local/bin/lodos-bwrap SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt XDG_DATA_DIRS=/home/lodos/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share /bin/bash -c 'echo $b64 | base64 -d | /bin/bash'\"" < /dev/null 2>&1 | tr -d '\r'
}
