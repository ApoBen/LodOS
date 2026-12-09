#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for guest/gamecenter/lodos_gamecenter/covers.py (stdlib unittest, no network)."""

from __future__ import annotations

import importlib.util
import sys
import tempfile
import threading
import unittest
from pathlib import Path

GC_DIR = Path(__file__).resolve().parent
if str(GC_DIR) not in sys.path:
    sys.path.insert(0, str(GC_DIR))

from lodos_gamecenter.covers import (  # noqa: E402
    CoverCache,
    _is_valid_image,
    capsule_candidate_urls,
    filter_and_sort_games,
    format_size,
    hero_candidate_urls,
)
from lodos_gamecenter.store import GameRecord  # noqa: E402


def make_game(**kw) -> GameRecord:
    base = dict(id="g1", name="Game", exe="game.exe")
    base.update(kw)
    return GameRecord(**base)


class CoverHelperTests(unittest.TestCase):
    def test_is_valid_image(self) -> None:
        self.assertTrue(_is_valid_image(b"\xff\xd8\xff" + b"\x00" * 16))
        self.assertTrue(_is_valid_image(b"\x89PNG\r\n\x1a\n" + b"\x00" * 16))
        self.assertTrue(_is_valid_image(b"RIFF\x00\x00\x00\x00WEBP" + b"\x00" * 8))
        self.assertTrue(_is_valid_image(b"GIF89a" + b"\x00" * 16))
        self.assertFalse(_is_valid_image(b""))
        self.assertFalse(_is_valid_image(b"\x00" * 8))  # too short
        self.assertFalse(_is_valid_image(b"not-an-image" + b"\x00" * 16))

    def test_capsule_candidate_urls(self) -> None:
        g = make_game(steam_appid=123, capsule_url="http://a/c.jpg", header_url="http://a/h.jpg")
        urls = capsule_candidate_urls(g)
        self.assertEqual(urls[0], "http://a/c.jpg")
        self.assertIn("https://shared.steamstatic.com/store_item_assets/steam/apps/123/library_600x900.jpg", urls)
        self.assertIn("http://a/h.jpg", urls)
        self.assertIn("https://shared.steamstatic.com/store_item_assets/steam/apps/123/header.jpg", urls)
        self.assertEqual(len(urls), len(set(urls)))  # no duplicates
        # no appid -> only explicit capsule
        self.assertEqual(capsule_candidate_urls(make_game(capsule_url="http://a/c.jpg")), ["http://a/c.jpg"])
        self.assertEqual(capsule_candidate_urls(make_game()), [])

    def test_hero_candidate_urls(self) -> None:
        g = make_game(steam_appid=42, hero_url="http://a/hero.jpg", header_url="http://a/h.jpg")
        urls = hero_candidate_urls(g)
        self.assertEqual(urls[0], "http://a/hero.jpg")
        self.assertIn("http://a/h.jpg", urls)
        self.assertIn("https://shared.steamstatic.com/store_item_assets/steam/apps/42/library_hero.jpg", urls)
        self.assertEqual(len(urls), len(set(urls)))
        self.assertEqual(hero_candidate_urls(make_game()), [])

    def test_format_size(self) -> None:
        self.assertEqual(format_size(0), "Bilinmiyor")
        self.assertEqual(format_size(-5), "Bilinmiyor")
        self.assertEqual(format_size(512), "512 B")
        self.assertEqual(format_size(1024), "1 KB")
        self.assertEqual(format_size(1536), "2 KB" if round(1.5) == 2 else "1 KB")
        self.assertTrue(format_size(5 * 1024**3).endswith("GB"))
        self.assertTrue(format_size(9 * 1024**4).endswith("TB"))


class FilterSortTests(unittest.TestCase):
    def test_filter_and_sort(self) -> None:
        games = [
            make_game(id="a", name="Zeta", installed=True, last_played=1),
            make_game(id="b", name="alpha", installed=False, last_played=5),
            make_game(id="c", name="Middle", installed=False, steam_appid=7),
        ]
        # query filter (case-insensitive substring)
        self.assertEqual([g.id for g in filter_and_sort_games(games, query="ALP")], ["b"])
        # installed filter counts downloading appids as installed
        inst = filter_and_sort_games(games, filt="installed", downloading_appids={7})
        self.assertEqual({g.id for g in inst}, {"a", "c"})
        not_inst = filter_and_sort_games(games, filt="not_installed")
        self.assertEqual({g.id for g in not_inst}, {"b", "c"})
        # az sort
        self.assertEqual([g.id for g in filter_and_sort_games(games, sort_by="az")], ["b", "c", "a"])
        # recent: most recent last_played first
        self.assertEqual([g.id for g in filter_and_sort_games(games, sort_by="recent")], ["b", "a", "c"])


class CoverCacheTests(unittest.TestCase):
    def test_path_for_and_cached_path(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cache = CoverCache(cache_dir=Path(td))
            p = cache.path_for("app/12:x")
            self.assertEqual(p.parent, Path(td))
            self.assertNotIn("/", p.name)  # unsafe chars sanitized
            self.assertIsNone(cache.cached_path("app/12:x"))
            p.write_bytes(b"\x00" * 16)
            self.assertEqual(cache.cached_path("app/12:x"), p)
            p.write_bytes(b"\x00" * 8)  # too small
            self.assertIsNone(cache.cached_path("app/12:x"))

    def test_fetch_async_cached_and_bad_urls(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cache = CoverCache(cache_dir=Path(td))
            key = "k1"
            p = cache.path_for(key)
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(b"\x89PNG\r\n\x1a\n" + b"\x00" * 16)
            done = []
            cache.fetch_async(key, [], done.append)
            self.assertEqual(done, [p])  # cache hit, callback called synchronously

            done2 = []
            cache.fetch_async("k2", ["", "ftp://x", None], done2.append)  # type: ignore[list-item]
            self.assertEqual(done2, [None])  # no valid http(s) urls

    def test_avatar_key(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cache = CoverCache(cache_dir=Path(td))
            k = cache.avatar_key("https://example.com/a.png")
            self.assertTrue(k.startswith("avatar_"))
            self.assertEqual(len(k), len("avatar_") + 16)
            self.assertEqual(k, cache.avatar_key("https://example.com/a.png"))  # deterministic
            self.assertNotEqual(k, cache.avatar_key("https://example.com/b.png"))


if __name__ == "__main__":
    unittest.main(verbosity=2)