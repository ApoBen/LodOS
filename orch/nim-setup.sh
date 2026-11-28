#!/usr/bin/env bash
# NVIDIA NIM anahtarını kaydet + doğrudan test et (Termux'tan: ssh -t <pc> /mnt/SSD/LodOS/orch/nim-setup.sh)
K=/mnt/SSD/LodOS/orch/local/nim.key
read -rsp 'NVIDIA NIM API anahtarını yapıştır (nvapi-..., görünmez), Enter: ' k; echo
[ -n "$k" ] || { echo "Boş, iptal."; exit 1; }
printf %s "$k" > "$K"; chmod 600 "$K"; unset k
echo "Kaydedildi. NIM doğrudan test ediliyor (en fazla 90 sn)..."
curl -s -m90 -w '\n[HTTP %{http_code}, %{time_total}s]\n' https://integrate.api.nvidia.com/v1/chat/completions \
  -H "Authorization: Bearer $(cat $K)" -H 'Content-Type: application/json' \
  -d '{"model":"moonshotai/kimi-k3.1-pro","messages":[{"role":"user","content":"Reply with exactly: nim ok"}],"max_tokens":200}' | tail -c 300
echo "$(date '+%F %T') nim key set via nim-setup.sh" >> /mnt/SSD/LodOS/orch/logs/runner.log
