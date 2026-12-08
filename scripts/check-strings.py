#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Check Android string resources: every locale must define the same keys.

Stdlib only (xml). Exits non-zero listing missing/extra keys per locale.
Usage: scripts/check-strings.py [res_dir]  (default: android/app/src/main/res)
NOTE: tools/check-strings.py is the fuller checker (placeholders, escapes);
this is the minimal key-parity check used by orch/accept/T496.sh.
"""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def keys(path: Path) -> set:
    return {el.get("name") for el in ET.parse(path).getroot() if el.tag == "string"}


def main() -> int:
    repo = Path(__file__).resolve().parent.parent
    res = Path(sys.argv[1]) if len(sys.argv) > 1 else repo / "android/app/src/main/res"
    default = res / "values" / "strings.xml"
    if not default.exists():
        print(f"check-strings: missing {default}", file=sys.stderr)
        return 1
    base = keys(default)
    rc = 0
    for locale_dir in sorted(res.glob("values-*")):
        f = locale_dir / "strings.xml"
        if not f.exists():
            print(f"check-strings: missing {f}", file=sys.stderr)
            rc = 1
            continue
        missing = sorted(base - keys(f))
        extra = sorted(keys(f) - base)
        for k in missing:
            print(f"check-strings: {locale_dir.name}/strings.xml missing key '{k}'", file=sys.stderr)
        for k in extra:
            print(f"check-strings: {locale_dir.name}/strings.xml has key not in default: '{k}'", file=sys.stderr)
        if missing or extra:
            rc = 1
    if rc == 0:
        print(f"check-strings: OK ({len(base)} keys, locales: "
              + ", ".join(d.name for d in sorted(res.glob("values-*")) if (d / "strings.xml").exists()) + ")")
    return rc


if __name__ == "__main__":
    sys.exit(main())