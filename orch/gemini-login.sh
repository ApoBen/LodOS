#!/usr/bin/env bash
# Gemini CLI (AI Pro) girişi, Termux'tan: ssh -t <pc> /mnt/SSD/LodOS/orch/gemini-login.sh
# Tarayıcısız: çıkan adresi telefonda aç, Google ile onayla, verilen kodu buraya yapıştır.
export PATH=$HOME/.nvm/versions/node/v24.19.0/bin:$PATH NO_BROWSER=true
cd /tmp
unset GEMINI_API_KEY GOOGLE_API_KEY
export GEMINI_DEFAULT_AUTH_TYPE=oauth-personal
printf '{\n  "security": { "auth": { "selectedType": "oauth-personal" } }\n}\n' > "$HOME/.gemini/settings.json"
echo "== Gemini CLI girişi =="
echo "Menü çıkarsa: \"Sign in with Google\" (Google ile giriş) seç, API key DEĞİL."
echo "Adres çıkınca telefonda aç -> Google hesabını seç -> izin ver -> kodu kopyala -> buraya yapıştır."
echo "Giriş bitince /quit yaz (ya da Ctrl+C iki kez)."
script -q -c gemini /tmp/gemini-login-session.log
if timeout 90 gemini -p "Reply with exactly: gemini ok" </dev/null 2>&1 | tee /tmp/gemini-login-test.txt | grep -q "gemini ok"; then
  echo "TAMAM: Gemini CLI çalışıyor."
  echo "$(date '+%F %T') gemini cli login via gemini-login.sh" >> /mnt/SSD/LodOS/orch/logs/runner.log
else
  echo "HATA:"; grep -v 256-color /tmp/gemini-login-test.txt | head -5
fi
