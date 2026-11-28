#!/usr/bin/env bash
# Codex hesabını değiştir (Termux'tan: ssh -t <pc> /mnt/SSD/LodOS/orch/codex-switch.sh).
# Tarayıcısız giriş (device-auth), sonra runner'ın codex beklemesini ve kapanma beklemesini kaldırır.
set -u
R=/mnt/SSD/LodOS; S=$R/orch/state
CODEX=$HOME/.local/bin/codex
echo "== Codex hesap değiştirme =="
$CODEX login status 2>&1 | head -1
read -r -p "Çıkış yapıp yeni hesapla girilsin mi? [E/h] " a
case "${a:-E}" in h|H|n|N) echo "İptal."; exit 0;; esac
$CODEX logout >/dev/null 2>&1
echo "Aşağıdaki adresi telefonda aç ve kodu gir:"
if ! $CODEX login --device-auth; then echo "Giriş başarısız, tekrar dene."; exit 1; fi
$CODEX login status 2>&1 | head -1
rm -f "$S/codex_limited_until" "$S/codex_limited_until.notified" "$S/hold_shutdown_until"
echo "$(date '+%F %T') CODEX account switched via codex-switch.sh" >> $R/orch/logs/runner.log
echo "Tamam. Runner birkaç dakika içinde Codex ile devam eder. Son durum:"
tail -3 $R/orch/logs/runner.log
