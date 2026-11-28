#!/usr/bin/env bash
# Gemini CLI (AI Pro) girişi, Termux'tan: ssh -t <pc> /mnt/SSD/LodOS/orch/gemini-login.sh
# Tarayıcısız: çıkan adresi telefonda aç, Google ile onayla, verilen kodu buraya yapıştır.
export PATH=$HOME/.nvm/versions/node/v24.19.0/bin:$PATH NO_BROWSER=true
cd /tmp
echo "== Gemini CLI girişi =="
echo "Menü çıkarsa: \"Sign in with Google\" (Google ile giriş) seç, API key DEĞİL."
echo "Adres çıkınca telefonda aç -> Google hesabını seç -> izin ver -> kodu kopyala -> buraya yapıştır."
echo "Giriş bitince /quit yaz (ya da Ctrl+C iki kez)."
gemini
if [ -s "$HOME/.gemini/oauth_creds.json" ]; then
  echo "Giriş kaydedildi. Test ediliyor..."
  timeout 120 gemini -p "Reply with exactly: gemini ok" 2>&1 | tail -2
  echo "$(date '+%F %T') gemini cli login via gemini-login.sh" >> /mnt/SSD/LodOS/orch/logs/runner.log
else
  echo "Giriş yapılmadı (oauth_creds.json yok). Tekrar dene."
fi
