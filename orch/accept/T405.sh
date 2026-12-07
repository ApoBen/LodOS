#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/gnome51-display.md; [ -s $f ] || { echo "no doc"; exit 1; }
grep -qE '^SEARCHED=.{30,}' $f || { echo SEARCHED; exit 1; }
grep -qE '^OPTIONS=[2-9]' $f || { echo "OPTIONS>=2"; exit 1; }
grep -qE '^CHOSEN=.{20,}' $f || { echo CHOSEN; exit 1; }
grep -qE '^INPUT=.{10,}' $f || { echo INPUT; exit 1; }
grep -qE '^COPIES_PER_FRAME=[0-9]' $f || { echo COPIES_PER_FRAME; exit 1; }
grep -qE '^NEXT=.{10,}' $f || { echo NEXT; exit 1; }
grep -q 'gitlab.gnome.org' $f || { echo "cite mutter source"; exit 1; }
grep -qiE 'devkit' $f && grep -qiE 'screencast' $f || { echo "must cover devkit and screencast"; exit 1; }
echo PASS
