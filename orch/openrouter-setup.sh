#!/usr/bin/env bash
# OpenRouter anahtarını kaydet + ücretsiz kodlama modellerini test et
# Termux'tan: ssh -t <pc> /mnt/SSD/LodOS/orch/openrouter-setup.sh   (PC'de: bash orch/openrouter-setup.sh)
K=/mnt/SSD/LodOS/orch/local/openrouter.key
read -rsp 'OpenRouter API anahtarını yapıştır (sk-or-..., görünmez), Enter: ' k; echo
[ -n "$k" ] || { echo "Boş, iptal."; exit 1; }
printf %s "$k" > "$K"; chmod 600 "$K"; unset k
echo "Kaydedildi. Hesap limiti:"
curl -s -m20 https://openrouter.ai/api/v1/key -H "Authorization: Bearer $(cat $K)" | python3 -c 'import sys,json
d=json.load(sys.stdin).get("data",{}); print("  free_tier:",d.get("is_free_tier"),"| limit:",d.get("limit"),"| usage:",d.get("usage"))' 2>/dev/null
echo "Ücretsiz kodlama modelleri:"
curl -s -m30 https://openrouter.ai/api/v1/models | python3 -c 'import sys,json
ms=[m["id"] for m in json.load(sys.stdin)["data"] if m["id"].endswith(":free")]
c=[m for m in ms if any(x in m for x in ("coder","qwen3","deepseek","kimi","glm","devstral","gpt-oss","minimax"))]
print("  "+"\n  ".join(c[:15])); open("/mnt/SSD/LodOS/orch/local/openrouter-free-models.txt","w").write("\n".join(ms))'
echo "$(date '+%F %T') openrouter key set via openrouter-setup.sh" >> /mnt/SSD/LodOS/orch/logs/runner.log
echo "Tamam. Claude'a haber ver, runner'a bağlasın."
