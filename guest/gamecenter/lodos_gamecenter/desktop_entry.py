# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Linux .desktop entry for a Game Center game ("Masaüstüne ekle", T478)."""

from __future__ import annotations

import json
import re
from pathlib import Path

from .store import GameRecord

_ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
_SAFE_ARG_RE = re.compile(r"^[A-Za-z0-9_./=:,+-]+$")


def _exec_arg(arg: str) -> str:
    # Desktop Entry spec: quote args with spaces/specials in double quotes; escape \ " ` $ inside
    if _SAFE_ARG_RE.match(arg):
        return arg
    body = re.sub(r'(["`$\\])', r"\\\\\1", arg)
    return f'"{body}"'


def _single_line(text: str) -> str:
    return re.sub(r"[\x00-\x1f\x7f]+", " ", text).strip()


def game_launch_args(game: GameRecord) -> list[str]:
    """Arguments for lodos-launch-game that start this game (Steam appid or exe)."""
    if game.steam_appid > 0:
        return ["--steam-appid", str(game.steam_appid), "--name", _single_line(game.name)]
    args = ["--exe", game.exe, "--name", _single_line(game.name)]
    if game.args:
        args += ["--args", json.dumps(game.args)]
    return args


def desktop_entry_text(game: GameRecord, icon: str = "") -> str:
    name = _single_line(game.name) or game.id
    exec_line = " ".join(["lodos-launch-game", *(_exec_arg(a) for a in game_launch_args(game))])
    lines = [
        "[Desktop Entry]",
        "Type=Application",
        f"Name={name}",
        f"Exec={exec_line}",
        "Terminal=false",
        "Categories=Game;",
    ]
    if icon:
        lines.append(f"Icon={_single_line(icon)}")
    return "\n".join(lines) + "\n"


def write_game_desktop_entry(game: GameRecord, apps_dir: Path, icon: str = "") -> Path:
    """Write ~/.local/share/applications/lodos-game-<id>.desktop; returns its path."""
    if not _ID_RE.match(game.id):
        raise ValueError(f"unsafe game id: {game.id!r}")
    apps_dir.mkdir(parents=True, exist_ok=True)
    path = apps_dir / f"lodos-game-{game.id}.desktop"
    tmp = path.with_suffix(".desktop.tmp")
    tmp.write_text(desktop_entry_text(game, icon), encoding="utf-8")
    tmp.chmod(0o755)
    tmp.replace(path)
    return path
