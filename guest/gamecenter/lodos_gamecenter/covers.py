# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Local cover cache, lazy async downloader, and library filter/sort helpers."""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
from pathlib import Path
import threading
from typing import Callable, Iterable
import urllib.error
import urllib.request

from .store import GameRecord

DEFAULT_CACHE_DIR = Path.home() / ".cache" / "lodos-gamecenter" / "covers"

_STEAM_CDN = "https://shared.steamstatic.com/store_item_assets/steam/apps"


def _is_valid_image(data: bytes) -> bool:
    if len(data) < 16:
        return False
    return (
        data.startswith(b"\xff\xd8\xff")  # JPEG
        or data.startswith(b"\x89PNG\r\n\x1a\n")  # PNG
        or (data[:4] == b"RIFF" and data[8:12] == b"WEBP")  # WebP
        or data[:6] in (b"GIF87a", b"GIF89a")
    )


def capsule_candidate_urls(game: GameRecord) -> list[str]:
    urls: list[str] = []
    if game.capsule_url:
        urls.append(game.capsule_url)
    if game.steam_appid > 0:
        fallback_capsule = f"{_STEAM_CDN}/{game.steam_appid}/library_600x900.jpg"
        if fallback_capsule not in urls:
            urls.append(fallback_capsule)
        if game.header_url and game.header_url not in urls:
            urls.append(game.header_url)
        fallback_header = f"{_STEAM_CDN}/{game.steam_appid}/header.jpg"
        if fallback_header not in urls:
            urls.append(fallback_header)
    return urls


def hero_candidate_urls(game: GameRecord) -> list[str]:
    urls: list[str] = []
    if game.hero_url:
        urls.append(game.hero_url)
    if game.header_url and game.header_url not in urls:
        urls.append(game.header_url)
    if game.steam_appid > 0:
        for suffix in ("library_hero.jpg", "header.jpg"):
            u = f"{_STEAM_CDN}/{game.steam_appid}/{suffix}"
            if u not in urls:
                urls.append(u)
    return urls


def format_size(num_bytes: int) -> str:
    if num_bytes <= 0:
        return "Bilinmiyor"
    units = ("B", "KB", "MB", "GB", "TB")
    val = float(num_bytes)
    for unit in units:
        if val < 1024.0 or unit == units[-1]:
            return f"{val:.1f} {unit}" if unit in ("GB", "TB") else f"{int(round(val))} {unit}"
        val /= 1024.0
    return f"{num_bytes} B"


def filter_and_sort_games(
    games: Iterable[GameRecord],
    query: str = "",
    filt: str = "all",
    sort_by: str = "recent",
    downloading_appids: set[int] | None = None,
) -> list[GameRecord]:
    """Filter games by search query and install state ('all'|'installed'|'not_installed') and sort."""
    q = query.strip().lower()
    dl_ids = downloading_appids or set()
    out = []
    for g in games:
        if q and q not in g.name.lower():
            continue
        is_inst_or_dl = g.installed or (g.steam_appid > 0 and g.steam_appid in dl_ids)
        if filt == "installed" and not is_inst_or_dl:
            continue
        if filt == "not_installed" and g.installed:
            continue
        out.append(g)

    if sort_by == "az":
        out.sort(key=lambda g: (g.name.lower(), g.id))
    elif sort_by == "installed":
        out.sort(key=lambda g: (not g.installed, g.name.lower(), g.id))
    else:  # "recent": recently played first, then installed, then A-Z
        out.sort(key=lambda g: (-int(g.last_played or 0), not g.installed, g.name.lower(), g.id))
    return out


class CoverCache:
    """Disk-backed, thread-pooled lazy image cache for Steam capsules, heroes, and avatars."""

    def __init__(self, cache_dir: Path | str | None = None, max_workers: int = 4) -> None:
        self.cache_dir = Path(cache_dir) if cache_dir else DEFAULT_CACHE_DIR
        self._pool = ThreadPoolExecutor(max_workers=max_workers, thread_name_prefix="gc-cover")
        self._lock = threading.Lock()
        self._inflight: dict[str, list[Callable[[Path | None], None]]] = {}
        self._failed: set[str] = set()

    def path_for(self, key: str) -> Path:
        safe = "".join(c if c.isalnum() or c in "-_" else "_" for c in key)
        return self.cache_dir / f"{safe}.img"

    def cached_path(self, key: str) -> Path | None:
        p = self.path_for(key)
        try:
            if p.is_file() and p.stat().st_size >= 16:
                return p
        except OSError:
            pass
        return None

    def fetch_async(
        self,
        key: str,
        urls: list[str],
        on_done: Callable[[Path | None], None],
    ) -> None:
        existing = self.cached_path(key)
        if existing is not None:
            on_done(existing)
            return
        clean_urls = [u for u in urls if u and u.startswith(("http://", "https://"))]
        if not clean_urls:
            on_done(None)
            return
        with self._lock:
            if key in self._failed:
                on_done(None)
                return
            if key in self._inflight:
                self._inflight[key].append(on_done)
                return
            self._inflight[key] = [on_done]
        self._pool.submit(self._download_worker, key, clean_urls)

    def _download_worker(self, key: str, urls: list[str]) -> None:
        dest = self.path_for(key)
        result: Path | None = None
        for url in urls:
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "LodOS-GameCenter/1.0"})
                with urllib.request.urlopen(req, timeout=8.0) as resp:
                    if getattr(resp, "status", 200) >= 400:
                        continue
                    data = resp.read(4 * 1024 * 1024)
                if not _is_valid_image(data):
                    continue
                self.cache_dir.mkdir(parents=True, exist_ok=True)
                tmp = dest.with_name(f".{dest.name}.{os.getpid()}.{threading.get_ident()}.tmp")
                tmp.write_bytes(data)
                tmp.replace(dest)
                result = dest
                break
            except (OSError, urllib.error.URLError, ValueError):
                continue

        with self._lock:
            callbacks = self._inflight.pop(key, [])
            if result is None:
                self._failed.add(key)
        for cb in callbacks:
            cb(result)

    def avatar_key(self, url: str) -> str:
        digest = hashlib.sha1(url.encode("utf-8")).hexdigest()[:16]
        return f"avatar_{digest}"
