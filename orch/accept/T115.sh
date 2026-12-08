#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
T=native/vk-bridge/test
grep -q 'pthread_create' $T/desc_template_test.c
grep -q 'icd_find_desc_template' $T/desc_template_test.c
grep -q 'icd/icd.c' $T/desc_template_test.c
timeout 10m bash $T/desc_template_test.sh >/tmp/T115.log 2>&1 || { tail -30 /tmp/T115.log; exit 1; }
grep -qiE 'AddressSanitizer|runtime error' /tmp/T115.log && { grep -iE 'AddressSanitizer|runtime error' /tmp/T115.log | head; exit 1; }
tail -1 /tmp/T115.log | grep -q 'desc_template ok threads=4 iters=1000'
grep -q 'fsanitize=address' $T/desc_template_test.sh
echo PASS
