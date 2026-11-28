#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
L=scripts/lib/keyboard-env.sh
test -f $L
bash -n $L; bash -n scripts/pc-guest-init.sh; bash -n scripts/pc-desktop.sh
t() { env -i PATH=/usr/bin:/bin "$@" bash -c "source $L; $CMD"; }
CMD=lodos_osk_on
t LODOS_OSK=squeekboard || { echo "osk squeekboard"; exit 1; }
t LODOS_OSK=1 || { echo "osk 1 back-compat"; exit 1; }
! t LODOS_OSK=none || { echo "osk none"; exit 1; }
! t || { echo "osk unset"; exit 1; }
CMD=lodos_ime_on
t LODOS_IME=1 || { echo "ime 1"; exit 1; }
! t LODOS_IME=0 || { echo "ime 0"; exit 1; }
CMD=lodos_xkb_layout
[ "$(t)" = us ] || { echo "layout default"; exit 1; }
[ "$(t XKB_DEFAULT_LAYOUT=tr)" = tr ] || { echo "layout tr"; exit 1; }
! grep -qE 'LODOS_OSK:-}" = 1' scripts/pc-guest-init.sh || { echo "old OSK test left"; exit 1; }
grep -q 'keyboard-env.sh' scripts/pc-guest-init.sh
grep -q 'lodos_osk_on' scripts/pc-guest-init.sh
grep -q 'lodos-ime.service' scripts/pc-guest-init.sh
grep -q 'XKB_DEFAULT_LAYOUT' scripts/pc-guest-init.sh
grep -q 'LODOS_OSK=squeekboard' scripts/pc-desktop.sh
grep -q 'keyboard-env.sh' docs/design/ime-bridge.md
echo PASS
