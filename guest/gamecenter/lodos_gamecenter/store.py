# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Library & per-game profile persistence in ~/.config/lodos-gamecenter/."""

from __future__ import annotations

from dataclasses import asdict, dataclass, field
import errno
import json
import os
from pathlib import Path
import re
import stat
from typing import Iterable

from .schema import GameCenterProfile, apply_setting

DEFAULT_CONFIG_DIR = Path.home() / ".config" / "lodos-gamecenter"


def _upgrade(raw: dict) -> dict:
    """Profiles written before "auto" existed hold the old default as if it had been chosen."""
    if "dxvkAuto" not in raw and raw.get("dxvkVersion") == "2.6.1-gplasync":
        return {**raw, "dxvkVersion": "auto"}
    return raw


@dataclass
class GameRecord:
    id: str
    name: str
    exe: str
    args: list[str] = field(default_factory=list)
    steam_appid: int = 0  # >0: Steam game from the Android bridge (not persisted in library.json)
    capsule_url: str = ""
    hero_url: str = ""
    header_url: str = ""
    installed: bool = True
    last_played: int = 0


def slugify_game_id(name: str, existing: set[str]) -> str:
    base = re.sub(r"[^a-z0-9]+", "-", name.strip().lower()).strip("-") or "game"
    candidate = base
    n = 2
    while candidate in existing:
        candidate = f"{base}-{n}"
        n += 1
    return candidate


def _atomic_write_json(path: Path, payload: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(path)


def _find_hades_on_sdcard(roots: Iterable[Path] = (Path("/sdcard"),)) -> str | None:
    """Runtime discovery fallback when $HADES_EXE is unset in desktop session env."""
    skip_dirs = {
        "Android",
        "DCIM",
        "Pictures",
        "Music",
        "Movies",
        "Notifications",
        "Alarms",
        "Ringtones",
        "Podcasts",
        "Audiobooks",
        "Recordings",
        ".thumbnails",
    }
    for root in roots:
        if not root.is_dir():
            continue
        # BFS depth-limited (max depth 6) so large /sdcard trees return quickly.
        queue: list[tuple[Path, int]] = [(root, 0)]
        while queue:
            cur, depth = queue.pop(0)
            try:
                vk = cur / "x64Vk" / "Hades.exe"
                if vk.is_file():
                    return str(vk)
                direct = cur / "Hades.exe"
                if direct.is_file() and cur.name == "x64Vk":
                    return str(direct)
            except OSError:
                continue
            if depth >= 6:
                continue
            try:
                for entry in sorted(cur.iterdir()):
                    if not entry.is_dir():
                        continue
                    if entry.name.startswith(".") or entry.name in skip_dirs:
                        continue
                    queue.append((entry, depth + 1))
            except OSError:
                continue
    return None


class GameStore:
    def __init__(self, config_dir: Path | str | None = None) -> None:
        self.config_dir = Path(config_dir) if config_dir else DEFAULT_CONFIG_DIR
        self.library_path = self.config_dir / "library.json"
        self.profiles_path = self.config_dir / "profiles.json"

    def load_games(self) -> list[GameRecord]:
        if not self.library_path.is_file():
            return []
        raw = json.loads(self.library_path.read_text(encoding="utf-8"))
        if not isinstance(raw, list):
            return []
        games: list[GameRecord] = []
        for item in raw:
            if not isinstance(item, dict):
                continue
            exe = str(item.get("exe", "")).strip()
            name = str(item.get("name", "")).strip()
            gid = str(item.get("id", "")).strip()
            args = [str(a) for a in item.get("args", []) if isinstance(a, str)]
            if gid and name and exe:
                games.append(GameRecord(id=gid, name=name, exe=exe, args=args))
        return games

    def save_games(self, games: list[GameRecord]) -> None:
        _atomic_write_json(
            self.library_path,
            [{"id": g.id, "name": g.name, "exe": g.exe, "args": g.args} for g in games],
        )

    def load_profiles(self) -> dict[str, GameCenterProfile]:
        if not self.profiles_path.is_file():
            return {}
        raw = json.loads(self.profiles_path.read_text(encoding="utf-8"))
        if not isinstance(raw, dict):
            return {}
        return {str(k): GameCenterProfile.from_dict(_upgrade(v)) for k, v in raw.items() if isinstance(v, dict)}

    def save_profiles(self, profiles: dict[str, GameCenterProfile]) -> None:
        _atomic_write_json(self.profiles_path, {k: {**v.to_dict(), "dxvkAuto": True} for k, v in profiles.items()})

    def get_profile(self, game_id: str) -> GameCenterProfile:
        return self.load_profiles().get(game_id, GameCenterProfile())

    def save_profile(self, game_id: str, profile: GameCenterProfile) -> None:
        profiles = self.load_profiles()
        profiles[game_id] = profile
        self.save_profiles(profiles)

    def add_game(self, exe: str, name: str | None = None, args: list[str] | None = None) -> GameRecord:
        norm_exe = os.path.normpath(exe.strip())
        games = self.load_games()
        for existing in games:
            if os.path.normpath(existing.exe) == norm_exe:
                return existing
        derived_name = (name or "").strip() or Path(norm_exe).stem or "Game"
        gid = slugify_game_id(derived_name, {g.id for g in games})
        record = GameRecord(id=gid, name=derived_name, exe=norm_exe, args=list(args or []))
        games.append(record)
        self.save_games(games)
        return record

    def remove_game(self, game_id: str) -> list[GameRecord]:
        games = [g for g in self.load_games() if g.id != game_id]
        self.save_games(games)
        profiles = self.load_profiles()
        if game_id in profiles:
            profiles.pop(game_id, None)
            self.save_profiles(profiles)
        return games

    def find_game(self, query: str) -> GameRecord | None:
        q = query.strip().lower()
        games = self.load_games()
        for g in games:
            if g.id.lower() == q or g.name.lower() == q:
                return g
        for g in games:
            if Path(g.exe).name.lower() == q or g.exe.lower() == q:
                return g
        return None

    def set_profile_values(self, game_query: str, assignments: list[str]) -> tuple[GameRecord, GameCenterProfile]:
        game = self.find_game(game_query)
        if game is None:
            raise KeyError(f"game not found: {game_query}")
        profile = self.get_profile(game.id)
        for item in assignments:
            if "=" not in item:
                raise ValueError(f"expected key=value, got: {item!r}")
            key, value = item.split("=", 1)
            profile = apply_setting(profile, key.strip(), value.strip())
        self.save_profile(game.id, profile)
        return game, profile

    def ensure_preseeded_hades(self, sdcard_roots: Iterable[Path] = (Path("/sdcard"),)) -> GameRecord | None:
        env_exe = os.environ.get("HADES_EXE", "").strip()
        candidate: str | None = None
        if env_exe:
            try:
                st = os.stat(env_exe)
                if stat.S_ISREG(st.st_mode):
                    candidate = env_exe
            except OSError as exc:
                # `adb shell run-as` lacks MANAGE_EXTERNAL_STORAGE (EACCES on /sdcard),
                # while the host app still validates existence before launching.
                if exc.errno == errno.EACCES:
                    candidate = env_exe
        elif not any("hades" in g.name.lower() or Path(g.exe).name.lower() == "hades.exe" for g in self.load_games()):
            candidate = _find_hades_on_sdcard(sdcard_roots)
        if not candidate:
            return None
        return self.add_game(candidate, name="Hades")
