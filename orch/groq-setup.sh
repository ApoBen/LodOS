#!/usr/bin/env bash
# Groq anahtarını kaydet + test et (Termux'tan: ssh -t <pc> /mnt/SSD/LodOS/orch/groq-setup.sh)
K=/mnt/SSD/LodOS/orch/local/groq.key
echo "== 9Router: $(systemctl --user is-active 9router) =="
read -rsp 'Groq API anahtarını yapıştır (görünmez), Enter: ' k; echo
[ -n "$k" ] || { echo "Boş, iptal."; exit 1; }
printf %s "$k" > "$K"; chmod 600 "$K"; unset k
echo "Kaydedildi. Groq test ediliyor..."
r=$(curl -s -m60 https://api.groq.com/openai/v1/responses -H "Authorization: Bearer $(cat $K)" -H 'Content-Type: application/json' \
  -d '{"model":"openai/gpt-oss-120b","input":"Reply with exactly: groq ok"}')
if echo "$r" | grep -q 'groq ok'; then echo "TAMAM: Groq çalışıyor, runner yedek olarak kullanacak.";
else echo "HATA: $(echo "$r" | head -c 300)"; fi
echo "$(date '+%F %T') groq key set via groq-setup.sh" >> /mnt/SSD/LodOS/orch/logs/runner.log
