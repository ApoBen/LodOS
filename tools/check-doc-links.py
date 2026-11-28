#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Offline link and anchor checker for markdown docs and docs/site/*.html."""

from __future__ import annotations

import html.parser
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

LINE_ANCHOR_RE = re.compile(r"^L(\d+)(?:-L?(\d+))?$")
HEADING_RE = re.compile(r"^\s{0,3}#{1,6}\s+(.+?)\s*$")
MD_LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
HTML_ATTR_RE = re.compile(r"""(?:href|src)\s*=\s*(?:"([^"]*)"|'([^']*)')""", re.IGNORECASE)
FENCE_RE = re.compile(r"^\s*(`{3,}|~{3,})")


def github_slug(heading: str) -> str:
    """Compute GitHub-compatible anchor slug preserving Unicode/Turkish letters."""
    text = heading.strip().rstrip("#").strip()
    # Strip inline markdown link/code formatting inside headings: [label](url) -> label, `x` -> x
    text = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = text.replace("`", "")
    # Normalize dotted uppercase I so 'İ' maps cleanly to 'i' without stray U+0307.
    text = text.replace("\u0130", "i").lower().replace("\u0307", "")
    cleaned = []
    for ch in text:
        if ch.isalnum() or ch in ("_", "-", " "):
            cleaned.append("-" if ch == " " else ch)
    return "".join(cleaned)


def collect_md_anchors(text: str) -> set[str]:
    """Extract all GitHub-style heading slugs (including -1/-2 duplicates) from markdown."""
    anchors: set[str] = set()
    counts: dict[str, int] = {}
    in_fence = False
    fence_char = ""
    fence_len = 0

    for line in text.splitlines():
        m_fence = FENCE_RE.match(line)
        if m_fence:
            marker = m_fence.group(1)
            if not in_fence:
                in_fence = True
                fence_char = marker[0]
                fence_len = len(marker)
                continue
            elif marker[0] == fence_char and len(marker) >= fence_len:
                in_fence = False
                continue
        if in_fence:
            continue

        m_head = HEADING_RE.match(line)
        if not m_head:
            continue
        base = github_slug(m_head.group(1))
        if not base:
            continue
        idx = counts.get(base, 0)
        counts[base] = idx + 1
        anchors.add(base if idx == 0 else f"{base}-{idx}")

    # Also honor explicit HTML anchors inside markdown (<a id="..."> / <a name="...">).
    for m_id in re.finditer(r"""\b(?:id|name)\s*=\s*["']([^"']+)["']""", text, re.IGNORECASE):
        anchors.add(m_id.group(1))
    return anchors


class _HtmlIdParser(html.parser.HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.ids: set[str] = set()

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        for k, v in attrs:
            if k in ("id", "name") and v:
                self.ids.add(v)


def collect_html_ids(text: str) -> set[str]:
    parser = _HtmlIdParser()
    parser.feed(text)
    parser.close()
    return parser.ids


def _strip_inline_code(line: str) -> str:
    return re.sub(r"`[^`]*`", "", line)


def extract_links_from_md(text: str) -> list[tuple[int, str]]:
    """Return (1-based line, raw target) for markdown and embedded HTML links outside code blocks."""
    results: list[tuple[int, str]] = []
    in_fence = False
    fence_char = ""
    fence_len = 0

    for lineno, raw_line in enumerate(text.splitlines(), start=1):
        m_fence = FENCE_RE.match(raw_line)
        if m_fence:
            marker = m_fence.group(1)
            if not in_fence:
                in_fence = True
                fence_char = marker[0]
                fence_len = len(marker)
                continue
            elif marker[0] == fence_char and len(marker) >= fence_len:
                in_fence = False
                continue
        if in_fence:
            continue

        clean = _strip_inline_code(raw_line)
        for m in MD_LINK_RE.finditer(clean):
            raw = m.group(1).strip()
            if raw.startswith("<") and ">" in raw:
                raw = raw[1 : raw.index(">")].strip()
            else:
                # Strip optional markdown link title: url "title"
                raw = raw.split()[0] if raw.split() else ""
            if raw:
                results.append((lineno, raw))

        for m in HTML_ATTR_RE.finditer(clean):
            val = (m.group(1) if m.group(1) is not None else m.group(2) or "").strip()
            if val:
                results.append((lineno, val))
    return results


def extract_links_from_html(text: str) -> list[tuple[int, str]]:
    results: list[tuple[int, str]] = []
    in_comment = False
    for lineno, line in enumerate(text.splitlines(), start=1):
        work = line
        if in_comment:
            end = work.find("-->")
            if end < 0:
                continue
            work = work[end + 3 :]
            in_comment = False
        while "<!--" in work:
            s = work.find("<!--")
            e = work.find("-->", s + 4)
            if e < 0:
                work = work[:s]
                in_comment = True
                break
            work = work[:s] + work[e + 3 :]

        for m in HTML_ATTR_RE.finditer(work):
            val = (m.group(1) if m.group(1) is not None else m.group(2) or "").strip()
            if val:
                results.append((lineno, val))
    return results


def find_target_files(root: Path) -> list[Path]:
    """Return sorted list of markdown files (skipping orch/, third_party/) and docs/site/*.html."""
    files: set[Path] = set()
    if (root / ".git").exists():
        proc = subprocess.run(
            ["git", "-C", str(root), "ls-files", "--cached", "--others", "--exclude-standard", "--", "*.md", "docs/site/*.html"],
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode == 0:
            for rel in proc.stdout.splitlines():
                rel = rel.strip()
                if not rel:
                    continue
                p = Path(rel)
                if p.parts[0] in ("orch", "third_party") or "third_party" in p.parts:
                    continue
                if (root / p).is_file():
                    files.add(root / p)
            return sorted(files)

    for p in root.rglob("*.md"):
        rel = p.relative_to(root)
        if any(part in (".git", "orch", "third_party", "target", "build") for part in rel.parts):
            continue
        files.add(p)
    site_dir = root / "docs" / "site"
    if site_dir.is_dir():
        for p in site_dir.glob("*.html"):
            if p.is_file():
                files.add(p)
    return sorted(files)


def check_external_url(url: str) -> str | None:
    try:
        parsed = urlsplit(url)
    except ValueError as exc:
        return f"invalid URL syntax: {exc}"
    if not parsed.netloc or ("." not in parsed.netloc and not parsed.netloc.startswith("localhost")):
        return "missing host in URL"
    if any(ch.isspace() for ch in url):
        return "whitespace in URL"
    return None


def check_links(root: Path) -> tuple[int, list[str]]:
    root = root.resolve()
    files = find_target_files(root)
    md_anchor_cache: dict[Path, set[str]] = {}
    html_id_cache: dict[Path, set[str]] = {}
    line_count_cache: dict[Path, int] = {}

    def get_md_anchors(p: Path) -> set[str]:
        if p not in md_anchor_cache:
            md_anchor_cache[p] = collect_md_anchors(p.read_text(encoding="utf-8", errors="replace"))
        return md_anchor_cache[p]

    def get_html_ids(p: Path) -> set[str]:
        if p not in html_id_cache:
            html_id_cache[p] = collect_html_ids(p.read_text(encoding="utf-8", errors="replace"))
        return html_id_cache[p]

    def get_line_count(p: Path) -> int:
        if p not in line_count_cache:
            line_count_cache[p] = len(p.read_text(encoding="utf-8", errors="replace").splitlines())
        return line_count_cache[p]

    checked = 0
    broken: list[str] = []

    for src in files:
        rel_src = src.relative_to(root)
        text = src.read_text(encoding="utf-8", errors="replace")
        links = extract_links_from_html(text) if src.suffix.lower() == ".html" else extract_links_from_md(text)

        for lineno, raw_target in links:
            target = raw_target.strip()
            if target.startswith(("mailto:", "tel:", "javascript:", "data:")):
                continue

            if target.startswith(("http://", "https://")):
                checked += 1
                err = check_external_url(target)
                if err:
                    broken.append(f"BROKEN {rel_src}:{lineno} -> {raw_target} ({err})")
                continue

            if "://" in target:
                continue

            checked += 1
            path_part, _, frag_part = target.partition("#")
            path_no_q = unquote(path_part.split("?", 1)[0])
            frag = unquote(frag_part)

            dest = src if path_no_q == "" else (src.parent / path_no_q).resolve()

            if not dest.exists():
                broken.append(f"BROKEN {rel_src}:{lineno} -> {raw_target} (missing file)")
                continue

            if frag and dest.is_file():
                m_line = LINE_ANCHOR_RE.match(frag)
                if m_line:
                    start_line = int(m_line.group(1))
                    n_lines = get_line_count(dest)
                    if start_line < 1 or start_line > max(1, n_lines):
                        broken.append(
                            f"BROKEN {rel_src}:{lineno} -> {raw_target} (line #{frag} out of range 1..{n_lines})"
                        )
                    continue

                if dest.suffix.lower() == ".md":
                    anchors = get_md_anchors(dest)
                    norm_frag = frag.replace("\u0130", "i").lower().replace("\u0307", "")
                    if frag not in anchors and norm_frag not in anchors:
                        broken.append(
                            f"BROKEN {rel_src}:{lineno} -> {raw_target} (missing anchor #{frag})"
                        )
                elif dest.suffix.lower() in (".html", ".htm"):
                    if frag not in ("top", "") and frag not in get_html_ids(dest):
                        broken.append(
                            f"BROKEN {rel_src}:{lineno} -> {raw_target} (missing id #{frag})"
                        )

    return checked, broken


def main(argv: list[str] | None = None) -> int:
    root = Path(argv[0]) if argv else Path(".")
    if not root.is_dir():
        print(f"error: directory not found: {root}", file=sys.stderr)
        return 2
    checked, broken = check_links(root)
    for line in broken:
        print(line)
    print(f"LINKS checked={checked} broken={len(broken)}")
    return 1 if broken else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
