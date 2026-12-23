#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# lodos-system-info over a private bus, and the fastfetch wrapper. Needs dbus-daemon, gdbus and python3-gi on the PC.
set -eu
cd "$(dirname "$0")/../.."; T=$(mktemp -d); trap 'kill $BUS $SVC 2>/dev/null; rm -rf "$T"' EXIT
printf 'PRETTY_HOSTNAME="Masa"\nHARDWARE_VENDOR="Samsung"\nHARDWARE_MODEL="Galaxy Tab S9 Ultra"\n' > "$T/info"
dbus-daemon --session --nofork --address="unix:path=$T/bus" & BUS=$!
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$T/bus" LODOS_MACHINE_INFO="$T/info"
for _ in $(seq 50); do [ -S "$T/bus" ] && break; sleep 0.1; done
python3 -I scripts/guest/lodos-system-info & SVC=$!
gdbus wait --system --timeout 10 org.freedesktop.UDisks2
H="gdbus call --system -d org.freedesktop.hostname1 -o /org/freedesktop/hostname1 -m"
$H org.freedesktop.DBus.Properties.GetAll org.freedesktop.hostname1 | grep -q "'HardwareModel': <'Galaxy Tab S9 Ultra'>"
$H org.freedesktop.hostname1.SetPrettyHostname 'Yeni "ad"' false >/dev/null
grep -qx 'PRETTY_HOSTNAME="Yeni ad"' "$T/info"; grep -qx 'HARDWARE_VENDOR="Samsung"' "$T/info"
size=$(( $(stat -f -c '%b * %S' /) ))
gdbus call --system -d org.freedesktop.UDisks2 -o /org/freedesktop/UDisks2 -m org.freedesktop.DBus.ObjectManager.GetManagedObjects | grep -q "'Size': <uint64 $size>"
P="gdbus call --system -d org.freedesktop.PolicyKit1 -o /org/freedesktop/PolicyKit1/Authority -m org.freedesktop.PolicyKit1.Authority.CheckAuthorization"
$P "('unix-process', {})" org.freedesktop.hostname1.set-static-hostname '{}' 0 '' | grep -q '((true, false'
$P "('unix-process', {})" org.freedesktop.policykit.exec '{}' 0 '' | grep -q '((false, false'
gdbus call --system -d net.hadess.SwitcherooControl -o /net/hadess/SwitcherooControl -m org.freedesktop.DBus.Properties.GetAll net.hadess.SwitcherooControl | grep -q "'Default': <true>"
printf '#!/bin/sh\necho "$@"\n' > "$T/ff"; chmod +x "$T/ff"
ff() { HOME="$T" XDG_CONFIG_HOME= LODOS_FASTFETCH="$T/ff" script -qec "stty cols $1; sh scripts/guest/lodos-fastfetch ${2:-}" /dev/null | tr -d '\r'; }
C="-c /usr/share/lodos/fastfetch/config.jsonc"
[ "$(ff 120)" = "$C" ]; [ "$(ff 50)" = "$C --logo-position top" ]; [ "$(ff 50 '-c none')" = "-c none" ]
# the window shrinks 0.3 s after the start
late=$(HOME="$T" XDG_CONFIG_HOME= LODOS_FASTFETCH="$T/ff" script -qec 'stty rows 24 cols 80; (sleep 0.3; stty rows 40 cols 45 </dev/tty) & sh scripts/guest/lodos-fastfetch' /dev/null | tr -d '\r')
[ "$late" = "$C --logo-position top" ]
mkdir -p "$T/.config/fastfetch"; echo '{}' > "$T/.config/fastfetch/config.jsonc"; [ "$(ff 50)" = "" ]
echo IDENTITY_OK
