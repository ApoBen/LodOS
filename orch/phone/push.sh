#!/usr/bin/env bash
# Telefona bildirim: $1=başlık $2=metin. Önce Termux (Tailscale üzerinden ssh, mobil veride de çalışır), olmazsa adb.
# Termux kurulumu: pkg install openssh termux-api + Termux:API uygulaması + sshd; PC anahtarı ~/.ssh/lodos_termux.
# Adres/port orch/local/env içinde: TERMUX_HOST (tailscale ip), TERMUX_PORT (8022).
[ -f /mnt/SSD/LodOS/orch/local/env ] && . /mnt/SSD/LodOS/orch/local/env
t=${1:-LodOS}; m=${2:-}
if [ -n "${TERMUX_HOST:-}" ] && timeout 20 ssh -i "$HOME/.ssh/lodos_termux" -p "${TERMUX_PORT:-8022}" \
     -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new "$TERMUX_HOST" \
     "termux-notification --id lodos --priority high --sound --title $(printf %q "$t") --content $(printf %q "$m")" 2>/dev/null; then
  exit 0
fi
adb get-state 2>/dev/null | grep -q device && adb shell cmd notification post -S bigtext -t "$t" lodos "$m" >/dev/null 2>&1
true
