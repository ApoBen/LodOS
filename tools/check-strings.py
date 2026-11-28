#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Android strings.xml completeness, placeholder, and escape checker."""

from __future__ import annotations

import re
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

DEFAULT_RES_DIR = Path("android/app/src/main/res")

# Matches %% (escaped percent) OR Android/Java format specifier (%s, %1$s, %1$d, etc.).
FMT_TOKEN_RE = re.compile(
    r"%%|%(?:[1-9][0-9]*\$)?[-#+ 0,(]*(?:[0-9]+|\*)?(?:\.(?:[0-9]+|\*))?[bBhHsScCdoxXeEfgGaAtT]"
)
BRACE_TOKEN_RE = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")


def _raw_inner_text(elem: ET.Element) -> str:
    """Serialize inner text/children preserving literal backslash escapes from ElementTree."""
    parts = [elem.text or ""]
    for child in elem:
        parts.append(ET.tostring(child, encoding="unicode"))
    return "".join(parts)


def extract_placeholders(text: str) -> tuple[list[str], list[str]]:
    """Return (sorted format/brace placeholders, list of format syntax errors)."""
    errs: list[str] = []
    tokens: list[str] = []
    spans: list[tuple[int, int]] = []

    for m in FMT_TOKEN_RE.finditer(text):
        spans.append(m.span())
        tok = m.group(0)
        if tok != "%%":
            tokens.append(tok)

    # Check if there is an unescaped '%' not covered by valid FMT_TOKEN_RE when formatted.
    if tokens:
        covered = set()
        for s, e in spans:
            covered.update(range(s, e))
        for idx, ch in enumerate(text):
            if ch == "%" and idx not in covered:
                errs.append(f"invalid or unescaped '%' at offset {idx}")
                break

    for m in BRACE_TOKEN_RE.finditer(text):
        tokens.append("{" + m.group(1) + "}")

    return sorted(tokens), errs


def check_android_escapes(text: str) -> list[str]:
    """Check Android string escaping rules (unescaped apostrophe or trailing backslash)."""
    errs: list[str] = []
    stripped = text.strip()
    if stripped.startswith('"') and stripped.endswith('"') and len(stripped) >= 2:
        # Android double-quoted strings allow literal apostrophes inside quotes.
        return errs

    i = 0
    while i < len(text):
        ch = text[i]
        if ch == "\\":
            if i + 1 >= len(text):
                errs.append("dangling trailing backslash")
                break
            i += 2
            continue
        if ch == "'":
            errs.append(f"unescaped apostrophe (') at offset {i}; use \\'")
            break
        i += 1
    return errs


def parse_strings_xml(path: Path) -> dict[str, dict]:
    """Parse <string>, <plurals>, and <string-array> entries from a strings.xml file."""
    tree = ET.parse(path)
    root = tree.getroot()
    strings: dict[str, tuple[str, bool]] = {}
    plurals: dict[str, tuple[dict[str, str], bool]] = {}
    arrays: dict[str, tuple[list[str], bool]] = {}
    dup_errors: list[str] = []

    for child in root:
        name = child.attrib.get("name")
        if not name:
            continue
        translatable = child.attrib.get("translatable", "true").lower() != "false"
        if child.tag == "string":
            if name in strings:
                dup_errors.append(f"duplicate <string name='{name}'>")
            strings[name] = (_raw_inner_text(child), translatable)
        elif child.tag == "plurals":
            if name in plurals:
                dup_errors.append(f"duplicate <plurals name='{name}'>")
            qmap: dict[str, str] = {}
            for item in child.findall("item"):
                q = item.attrib.get("quantity", "")
                qmap[q] = _raw_inner_text(item)
            plurals[name] = (qmap, translatable)
        elif child.tag == "string-array":
            if name in arrays:
                dup_errors.append(f"duplicate <string-array name='{name}'>")
            items = [_raw_inner_text(item) for item in child.findall("item")]
            arrays[name] = (items, translatable)

    return {
        "strings": strings,
        "plurals": plurals,
        "arrays": arrays,
        "dup_errors": dup_errors,
    }


def check_res_dir(res_dir: Path) -> tuple[int, int, int, int, list[str]]:
    """Validate base values/strings.xml against all values-*/strings.xml locales."""
    base_file = res_dir / "values" / "strings.xml"
    if not base_file.is_file():
        return 0, 0, 1, 1, [f"ERROR missing base file: {base_file}"]

    files = sorted(res_dir.glob("values*/strings.xml"))
    parsed: dict[str, dict] = {}
    issues: list[str] = []
    errors = 0
    missing = 0

    for f in files:
        loc = f.parent.name
        try:
            parsed[loc] = parse_strings_xml(f)
        except ET.ParseError as exc:
            issues.append(f"ERROR {loc}/strings.xml XML parse failed: {exc}")
            errors += 1
            continue
        for derr in parsed[loc]["dup_errors"]:
            issues.append(f"ERROR {loc}/strings.xml: {derr}")
            errors += 1

    if "values" not in parsed:
        return len(files), 0, missing, errors, issues

    base = parsed["values"]
    base_strings = base["strings"]
    base_plurals = base["plurals"]
    base_arrays = base["arrays"]

    total_keys = len(base_strings) + len(base_plurals) + len(base_arrays)

    # Validate escapes & placeholder syntax in every parsed locale first.
    for loc, data in parsed.items():
        for k, (val, _) in data["strings"].items():
            for e in check_android_escapes(val):
                issues.append(f"ERROR {loc}/{k}: {e}")
                errors += 1
            _, ferrs = extract_placeholders(val)
            for e in ferrs:
                issues.append(f"ERROR {loc}/{k}: {e}")
                errors += 1
        for k, (qmap, _) in data["plurals"].items():
            for q, val in qmap.items():
                for e in check_android_escapes(val):
                    issues.append(f"ERROR {loc}/{k}[{q}]: {e}")
                    errors += 1
                _, ferrs = extract_placeholders(val)
                for e in ferrs:
                    issues.append(f"ERROR {loc}/{k}[{q}]: {e}")
                    errors += 1
        for k, (items, _) in data["arrays"].items():
            for idx, val in enumerate(items):
                for e in check_android_escapes(val):
                    issues.append(f"ERROR {loc}/{k}[{idx}]: {e}")
                    errors += 1
                _, ferrs = extract_placeholders(val)
                for e in ferrs:
                    issues.append(f"ERROR {loc}/{k}[{idx}]: {e}")
                    errors += 1

    # Compare every localized values-* directory against base values/.
    for loc, data in parsed.items():
        if loc == "values":
            continue

        for k, (bval, translatable) in base_strings.items():
            if not translatable:
                continue
            if k not in data["strings"]:
                issues.append(f"MISSING {loc}: <string name='{k}'>")
                missing += 1
                continue
            lval, _ = data["strings"][k]
            if not lval.strip() and bval.strip():
                issues.append(f"ERROR {loc}/{k}: empty translation")
                errors += 1
                continue
            b_ph, _ = extract_placeholders(bval)
            l_ph, _ = extract_placeholders(lval)
            if Counter(b_ph) != Counter(l_ph):
                issues.append(
                    f"ERROR {loc}/{k}: placeholder mismatch base={b_ph} != {loc}={l_ph}"
                )
                errors += 1

        for k in data["strings"]:
            if k not in base_strings:
                issues.append(f"EXTRA {loc}: unknown <string name='{k}'>")
                errors += 1
            elif not base_strings[k][1]:
                issues.append(f"ERROR {loc}/{k}: translates translatable='false' key")
                errors += 1

        for k, (bqmap, translatable) in base_plurals.items():
            if not translatable:
                continue
            if k not in data["plurals"]:
                issues.append(f"MISSING {loc}: <plurals name='{k}'>")
                missing += 1
                continue
            lqmap, _ = data["plurals"][k]
            b_all_ph = sorted({p for qv in bqmap.values() for p in extract_placeholders(qv)[0]})
            for q, qv in lqmap.items():
                l_ph, _ = extract_placeholders(qv)
                if b_all_ph and Counter(l_ph) != Counter(b_all_ph) and q in bqmap:
                    b_q_ph, _ = extract_placeholders(bqmap[q])
                    if Counter(l_ph) != Counter(b_q_ph):
                        issues.append(
                            f"ERROR {loc}/{k}[{q}]: placeholder mismatch expected={b_q_ph} got={l_ph}"
                        )
                        errors += 1
            if not lqmap:
                issues.append(f"ERROR {loc}/{k}: empty plurals")
                errors += 1

        for k in data["plurals"]:
            if k not in base_plurals:
                issues.append(f"EXTRA {loc}: unknown <plurals name='{k}'>")
                errors += 1

        for k, (bitems, translatable) in base_arrays.items():
            if not translatable:
                continue
            if k not in data["arrays"]:
                issues.append(f"MISSING {loc}: <string-array name='{k}'>")
                missing += 1
                continue
            litems, _ = data["arrays"][k]
            if len(litems) != len(bitems):
                issues.append(
                    f"ERROR {loc}/{k}: array length {len(litems)} != base {len(bitems)}"
                )
                errors += 1
            else:
                for idx, (bv, lv) in enumerate(zip(bitems, litems)):
                    b_ph, _ = extract_placeholders(bv)
                    l_ph, _ = extract_placeholders(lv)
                    if Counter(b_ph) != Counter(l_ph):
                        issues.append(
                            f"ERROR {loc}/{k}[{idx}]: placeholder mismatch base={b_ph} != {loc}={l_ph}"
                        )
                        errors += 1

        for k in data["arrays"]:
            if k not in base_arrays:
                issues.append(f"EXTRA {loc}: unknown <string-array name='{k}'>")
                errors += 1

    return len(parsed), total_keys, missing, errors, issues


def main(argv: list[str] | None = None) -> int:
    res_dir = Path(argv[0]) if argv else DEFAULT_RES_DIR
    if not res_dir.is_dir():
        print(f"error: directory not found: {res_dir}", file=sys.stderr)
        return 2
    locales, keys, missing, errors, issues = check_res_dir(res_dir)
    for line in issues:
        print(line)
    print(f"STRINGS locales={locales} keys={keys} missing={missing} errors={errors}")
    return 1 if (missing > 0 or errors > 0) else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
