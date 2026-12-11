#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
names="custom_game_import_dialog_message anticheat_warning_message settings_info_privacy_subtitle login_app_name"
bad=0
for f in android/winlator/src/main/res/values-*/strings.xml; do
  python3 -I -c 'import sys,xml.etree.ElementTree as E;E.parse(sys.argv[1])' "$f" || { echo "bad xml $f"; exit 1; }
  for n in app_name $names; do grep -E "name=\"$n\"" "$f" | grep -q GameNative && { echo "$f $n"; bad=1; }; done
done
[ $bad = 0 ] || exit 1
echo PASS
