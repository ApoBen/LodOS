#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Audit file classifications, SPDX headers, and GPL-3.0 compatibility of third-party/patched components."""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import subprocess
import sys

OWN_SOURCE_EXTS = {
    ".c", ".cc", ".cmake", ".comp", ".cpp", ".h", ".hpp",
    ".java", ".js", ".kt", ".kts", ".map", ".pa", ".py", ".rs", ".sh",
    ".toml", ".xml", ".yaml", ".yml",
}
OWN_SOURCE_NAMES = {"CMakeLists.txt", "gradlew", "pre-commit"}
GENERATED_PREFIXES = ("CMakeFiles/",)
EXEMPT_EXTS = {
    ".bat", ".gitignore", ".in", ".ini", ".jar", ".json", ".lock",
    ".md", ".png", ".properties", ".txt",
}
SPDX_RE = re.compile(
    r"SPDX-License-Identifier:\s*([A-Za-z0-9_.+\-()]+(?:\s+(?:OR|AND|WITH)\s+[A-Za-z0-9_.+\-()]+)*)",
    re.I,
)

COMPAT_PATTERNS = (
    "gpl-3.0-or-later",
    "gpl-3.0",
    "gpl-2.0-or-later",
    "gpl-2.0-only",
    "gpl-2.0",
    "lgpl-3.0-or-later",
    "lgpl-3.0",
    "lgpl-2.1-or-later",
    "lgpl-2.1",
    "lgpl-2.0",
    "apache-2.0",
    "apache 2.0",
    "bsd-3-clause",
    "bsd-2-clause",
    "bsd",
    "0bsd",
    "unlicense",
    "zlib",
    "isc",
    "mpl-2.0",
    "khronos",
    "mit",
)

INCOMPAT_PATTERNS = (
    "proprietary license",
    "proprietary software",
    "end user license agreement",
    "cc-by-nc",
    "cc by-nc",
    "non-commercial",
)


def git_tracked_files(root: Path) -> list[str]:
    proc = subprocess.run(
        ["git", "-C", str(root), "ls-files"],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode == 0:
        return [line for line in proc.stdout.splitlines() if line and not line.startswith("orch/")]
    out: list[str] = []
    for p in sorted(root.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(root).as_posix()
        if rel.startswith(".git/") or rel.startswith("orch/"):
            continue
        out.append(rel)
    return out


def is_gitignored(root: Path, rel_path: str) -> bool:
    if not (root / ".git").exists():
        return False
    proc = subprocess.run(
        ["git", "-C", str(root), "check-ignore", "-q", rel_path],
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.returncode == 0


def is_own_source(rel: str) -> bool:
    if any(rel.startswith(pref) for pref in GENERATED_PREFIXES):
        return False
    p = Path(rel)
    if p.suffix in EXEMPT_EXTS:
        return False
    return p.suffix in OWN_SOURCE_EXTS or p.name in OWN_SOURCE_NAMES


def detect_spdx(path: Path) -> str | None:
    try:
        with path.open("r", encoding="utf-8", errors="replace") as f:
            for idx, line in enumerate(f):
                if idx >= 20:
                    break
                m = SPDX_RE.search(line)
                if m:
                    return m.group(1).strip()
    except OSError:
        return None
    return None


def parse_third_party_md(root: Path) -> dict[str, tuple[str, str]]:
    """Return mapping of lowercased row key -> (license_text, evidence_desc) from THIRD_PARTY.md."""
    tp_path = root / "THIRD_PARTY.md"
    rows: dict[str, tuple[str, str]] = {}
    if not tp_path.is_file():
        return rows
    for lineno, line in enumerate(tp_path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        if not line.startswith("|"):
            continue
        cols = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cols) < 6 or cols[0].startswith("---") or cols[0].lower() == "name":
            continue
        name = cols[0].replace("`", "").strip()
        lic = cols[4].replace("`", "").strip()
        url = cols[1].replace("`", "").strip()
        key = name.lower()
        rows[key] = (lic, f"THIRD_PARTY.md#L{lineno}")
        if url:
            rows[url.lower()] = (lic, f"THIRD_PARTY.md#L{lineno}")
    return rows


def match_third_party_row(comp_name: str, comp_text: str, tp_rows: dict[str, tuple[str, str]]) -> tuple[str, str] | None:
    aliases = {
        "panvk-kbase": ("kbase series for panvk", "panvk-kbase-android"),
        "tawc": ("tawc (tawcroot/)", "tawc"),
        "mesa": ("mesa",),
        "mesa-turnip": ("mesa-turnip", "mesa (turnip)"),
        "bionic-vulkan-wrapper": ("bionic-vulkan-wrapper",),
        "wlroots": ("wlroots",),
        "amd-fsr1": ("amd-fsr1",),
    }
    candidates = [comp_name.lower(), *aliases.get(comp_name.lower(), ())]
    for cand in candidates:
        for k, val in tp_rows.items():
            if cand in k:
                return val
    low = comp_text.lower()
    for k, val in tp_rows.items():
        if k.startswith("https://") and k.rstrip(".git") in low:
            return val
    return None


def classify_license_text(lic_text: str) -> str:
    low = lic_text.lower()
    if "unknown" in low or "no license" in low or "not uniformly mit" in low:
        return "unknown"
    for pat in INCOMPAT_PATTERNS:
        if pat in low:
            return "no"
    if re.search(r"\bproprietary\b", low) and not any(
        re.search(rf"\b{re.escape(c)}\b", low) for c in COMPAT_PATTERNS
    ):
        return "no"
    for pat in COMPAT_PATTERNS:
        if re.search(rf"\b{re.escape(pat)}\b", low):
            return "yes"
    if "permission is hereby granted, free of charge" in low:
        return "yes"
    return "unknown"


def extract_license_summary(text: str) -> str | None:
    """Identify license from the first ~45 lines (titles, SPDX, explicit grants)."""
    head_lines = text.splitlines()[:45]
    head = "\n".join(head_lines)
    low = head.lower()

    for line in head_lines:
        m = re.match(r"^\s*(?:[-*]\s*)?(?:\*\*)?License(?:\*\*)?\s*:\s*(.+)$", line, re.I)
        if m:
            return m.group(1).strip()

    m = SPDX_RE.search(head)
    if m:
        return m.group(1).strip()

    # Standard FSF / OSI license headers (check before any proprietary keyword heuristics).
    if "gnu lesser general public license" in low or "gnu library general public license" in low:
        if "version 3" in low:
            return "LGPL-3.0-or-later"
        if "version 2.1" in low:
            return "LGPL-2.1"
        if "version 2" in low:
            return "LGPL-2.0"
        return "LGPL"

    if "gnu general public license" in low:
        if "version 3" in low:
            return "GPL-3.0-or-later"
        if "version 2" in low or "either version 2" in low:
            if "any later version" in low or "or (at your option)" in low:
                return "GPL-2.0-or-later"
            return "GPL-2.0-only (separate process)"
        return "GPL"

    if "apache license" in low and ("2.0" in low or "version 2" in low):
        return "Apache-2.0"
    if "mit license" in low or "permission is hereby granted, free of charge" in low:
        return "MIT"
    if "redistribution and use in source and binary forms" in low:
        if "neither the name" in low:
            return "BSD-3-Clause"
        return "BSD-2-Clause"
    if "isc license" in low:
        return "ISC"
    if "this is free and unencumbered software" in low or "the unlicense" in low:
        return "Unlicense"
    if "mozilla public license" in low and "2.0" in low:
        return "MPL-2.0"

    for pat in INCOMPAT_PATTERNS:
        if pat in low:
            return pat
    if re.search(r"\beula\b", low) or (
        "all rights reserved" in low
        and not any(g in low for g in ("permission is hereby granted", "redistribution", "free software", "apache"))
    ):
        return "proprietary (all rights reserved / EULA)"

    for pat in COMPAT_PATTERNS:
        if re.search(rf"\b{re.escape(pat)}\b", low):
            return pat.upper() if pat in ("mit", "isc", "bsd") else pat
    return None


def audit_component(
    root: Path, rel_dir: str, kind: str, tp_rows: dict[str, tuple[str, str]], local_only: bool
) -> dict[str, str | bool]:
    comp_dir = root / rel_dir
    comp_name = comp_dir.name
    readme_text = ""

    # 1) Dedicated license/copying/notice files in the component directory.
    lic_files = sorted(
        p for p in comp_dir.iterdir()
        if p.is_file() and any(p.name.upper().startswith(prefix) for prefix in ("LICENSE", "COPYING", "NOTICE"))
    )
    for lf in lic_files:
        txt = lf.read_text(encoding="utf-8", errors="replace")
        summary = extract_license_summary(txt)
        if summary:
            return {
                "component": rel_dir,
                "kind": kind,
                "license": summary,
                "evidence": lf.relative_to(root).as_posix(),
                "compatible": classify_license_text(summary),
                "local_only": local_only,
            }

    # 2) README.md in the component directory.
    readme = comp_dir / "README.md"
    if readme.is_file():
        readme_text = readme.read_text(encoding="utf-8", errors="replace")
        for line in readme_text.splitlines()[:45]:
            m = re.match(r"^\s*(?:[-*]\s*)?(?:\*\*)?License(?:\*\*)?\s*:\s*(.+)$", line, re.I)
            if m:
                lic = m.group(1).strip()
                return {
                    "component": rel_dir,
                    "kind": kind,
                    "license": lic,
                    "evidence": readme.relative_to(root).as_posix(),
                    "compatible": classify_license_text(lic),
                    "local_only": local_only,
                }

    # 3) Matching row in THIRD_PARTY.md.
    tp_match = match_third_party_row(comp_name, readme_text, tp_rows)
    if tp_match is not None:
        lic, evidence = tp_match
        return {
            "component": rel_dir,
            "kind": kind,
            "license": lic,
            "evidence": evidence,
            "compatible": classify_license_text(lic),
            "local_only": local_only,
        }

    # 4) Fallback scan of files directly inside the component directory.
    for f in sorted(comp_dir.iterdir()):
        if f.is_file():
            txt = f.read_text(encoding="utf-8", errors="replace")[:4096]
            summary = extract_license_summary(txt)
            if summary:
                return {
                    "component": rel_dir,
                    "kind": kind,
                    "license": summary,
                    "evidence": f.relative_to(root).as_posix(),
                    "compatible": classify_license_text(summary),
                    "local_only": local_only,
                }

    return {
        "component": rel_dir,
        "kind": kind,
        "license": "missing",
        "evidence": rel_dir,
        "compatible": "unknown" if local_only else "no",
        "local_only": local_only,
    }


def discover_components(root: Path, tracked: list[str]) -> list[tuple[str, str, bool]]:
    seen: dict[str, tuple[str, bool]] = {}
    for rel in tracked:
        parts = Path(rel).parts
        if len(parts) >= 2 and parts[0] == "patches":
            comp_rel = f"patches/{parts[1]}"
            if (root / comp_rel).is_dir():
                seen.setdefault(comp_rel, ("patches", False))
        elif "third_party" in parts:
            idx = parts.index("third_party")
            if idx + 1 < len(parts):
                comp_rel = "/".join(parts[: idx + 2])
                if (root / comp_rel).is_dir():
                    seen.setdefault(comp_rel, ("third_party", False))

    tp_root = root / "third_party"
    if tp_root.is_dir():
        for entry in sorted(tp_root.iterdir()):
            if not entry.is_dir():
                continue
            if entry.name == "src":
                subs = [s for s in sorted(entry.iterdir()) if s.is_dir()]
                if subs:
                    for s in subs:
                        rel_s = s.relative_to(root).as_posix()
                        seen.setdefault(rel_s, ("third_party", is_gitignored(root, rel_s)))
                    continue
            rel_e = entry.relative_to(root).as_posix()
            seen.setdefault(rel_e, ("third_party", is_gitignored(root, rel_e)))

    return [(k, v[0], v[1]) for k, v in sorted(seen.items())]


def render_markdown(
    summary: dict[str, int],
    shipped_components: list[dict[str, str | bool]],
    local_components: list[dict[str, str | bool]],
    nospdx_files: list[str],
    spdx_files: list[tuple[str, str]],
    counts_by_class: dict[str, int],
) -> str:
    lines = [
        "# LodOS License Audit",
        "",
        "Project license: `GPL-3.0-or-later` (`LICENSE`).",
        "Generated by `tools/license-audit.py`.",
        "",
        "## Summary",
        "",
        f"- Tracked files (excluding `orch/`): **{summary['files']}**",
        f"- Own source files: **{summary['own']}** (`spdx={summary['spdx']}`, `nospdx={summary['nospdx']}`)",
        f"- Classification counts: `own={counts_by_class['own']}`, `third_party={counts_by_class['third_party']}`, `patches={counts_by_class['patches']}`, `data={counts_by_class['data']}`, `docs={counts_by_class['docs']}`, `other={counts_by_class['other']}`",
        f"- Audited third-party/patch components: **{summary['thirdparty']}** (`unknown={summary['unknown']}`, `incompat={summary['incompat']}`)",
        "- Note: gitignored upstream checkouts under `third_party/src/` are listed in the local-only table below and never shipped in the repo.",
        "",
        "## Third-Party & Patched Components",
        "",
        "| Component | Kind | License | Evidence | GPL-3.0 Compatible |",
        "| :--- | :--- | :--- | :--- | :--- |",
    ]
    for row in shipped_components:
        lic = str(row["license"]).replace("|", "\\|")
        lines.append(
            f"| `{row['component']}` | {row['kind']} | {lic} | `{row['evidence']}` | {row['compatible']} |"
        )

    lines.extend([
        "",
        "## Local-only (not shipped)",
        "",
        "| Component | Kind | License | Evidence | Note |",
        "| :--- | :--- | :--- | :--- | :--- |",
    ])
    if local_components:
        for row in local_components:
            lic = str(row["license"]).replace("|", "\\|")
            lines.append(
                f"| `{row['component']}` | {row['kind']} | {lic} | `{row['evidence']}` | local-only (compatible: {row['compatible']}) |"
            )
    else:
        lines.append("| _none present locally_ | — | — | `third_party/src/` | gitignored local clones not present |")

    lines.extend(["", "## Own Source Files With SPDX", ""])
    if spdx_files:
        for rel, ident in spdx_files:
            lines.append(f"- `{rel}` (`{ident}`)")
    else:
        lines.append("_None yet._")

    lines.extend(["", f"## Own Source Files Lacking SPDX ({len(nospdx_files)})", ""])
    if nospdx_files:
        for rel in nospdx_files:
            lines.append(f"- `{rel}`")
    else:
        lines.append("_None._")
    lines.append("")
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Audit LodOS file classifications and licenses.")
    ap.add_argument("root", nargs="?", default=".", help="Repository root (default: .)")
    ap.add_argument("--markdown", metavar="OUT", help="Write markdown report to OUT")
    args = ap.parse_args(argv)

    root = Path(args.root).resolve()
    tracked = git_tracked_files(root)
    tp_rows = parse_third_party_md(root)

    counts_by_class = {"own": 0, "third_party": 0, "patches": 0, "data": 0, "docs": 0, "other": 0}
    spdx_files: list[tuple[str, str]] = []
    nospdx_files: list[str] = []

    for rel in tracked:
        parts = Path(rel).parts
        if "third_party" in parts:
            counts_by_class["third_party"] += 1
        elif rel.startswith("patches/"):
            counts_by_class["patches"] += 1
        elif rel.startswith("data/"):
            counts_by_class["data"] += 1
        elif rel.startswith("docs/") or rel.endswith(".md") or rel == "LICENSE":
            counts_by_class["docs"] += 1
        elif is_own_source(rel):
            counts_by_class["own"] += 1
            ident = detect_spdx(root / rel)
            if ident:
                spdx_files.append((rel, ident))
            else:
                nospdx_files.append(rel)
        else:
            counts_by_class["other"] += 1

    comp_specs = discover_components(root, tracked)
    shipped_components: list[dict[str, str | bool]] = []
    local_components: list[dict[str, str | bool]] = []
    unknown_count = 0
    incompat_count = 0

    for comp_rel, kind, local_only in comp_specs:
        res = audit_component(root, comp_rel, kind, tp_rows, local_only)
        if local_only:
            local_components.append(res)
            print(f"LOCAL-ONLY {res['component']}: {res['license']} ({res['evidence']})")
            continue
        shipped_components.append(res)
        if res["compatible"] == "unknown":
            unknown_count += 1
            print(f"UNKNOWN {res['component']}: {res['license']} ({res['evidence']})")
        elif res["compatible"] == "no":
            incompat_count += 1
            print(f"INCOMPAT {res['component']}: {res['license']} ({res['evidence']})")
        else:
            print(f"OK {res['component']}: {res['license']} ({res['evidence']})")

    summary = {
        "files": len(tracked),
        "own": counts_by_class["own"],
        "spdx": len(spdx_files),
        "nospdx": len(nospdx_files),
        "thirdparty": len(shipped_components) + len(local_components),
        "unknown": unknown_count,
        "incompat": incompat_count,
    }

    if args.markdown:
        out_path = Path(args.markdown)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(
            render_markdown(
                summary, shipped_components, local_components, nospdx_files, spdx_files, counts_by_class
            ),
            encoding="utf-8",
        )

    print(
        "SUMMARY "
        f"files={summary['files']} "
        f"own={summary['own']} "
        f"spdx={summary['spdx']} "
        f"nospdx={summary['nospdx']} "
        f"thirdparty={summary['thirdparty']} "
        f"unknown={summary['unknown']} "
        f"incompat={summary['incompat']}"
    )
    return 2 if incompat_count > 0 else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
