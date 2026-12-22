# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Bridge client talking to org.lodos.app via /run/lodos/game-launch.sock."""

from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import posixpath
import socket
import sys
from typing import Any

from .schema import GameCenterProfile, profile_to_launch_args
from .store import GameRecord, GameStore

DEFAULT_SOCKET_PATH = "/run/lodos/game-launch.sock"

ALLOWED_EXE_PREFIXES = (
    "/sdcard/",
    "/storage/emulated/",
    "/data/user/0/org.lodos.app/files/",
    "/data/data/org.lodos.app/files/",
    "/data/user/0/org.lodos.app/Steam/",
    "/data/data/org.lodos.app/Steam/",
)


class BridgeError(RuntimeError):
    """Raised when exe validation fails or the Android bridge rejects a launch."""


def user_message(exc: BaseException) -> str:
    """What the person sees; the technical reason goes to the log."""
    detail = str(exc)
    print(f"lodos-gamecenter: {detail}", file=sys.stderr)
    turkish = (os.environ.get("LC_ALL") or os.environ.get("LANG") or "tr").startswith(("tr", "C"))
    for keys, tr, en in (
        (("not found", "is not installed"), "Oyunun dosyası bulunamadı.", "The game file was not found."),
        (("not logged in",), "Önce Steam'e giriş yapın.", "Sign in to Steam first."),
        (("not enough space",), "Telefonda yeterli boş yer yok.", "Not enough free space on the phone."),
        (("outside allowed", "path", "filename"), "Bu konumdaki dosya açılamıyor. Oyunu telefonun depolamasına koyun.",
         "A file in this place cannot be opened. Put the game in the phone's storage."),
        (("socket missing", "connection failed", "empty response"), "LodOS uygulamasına ulaşılamadı. LodOS'u kapatıp yeniden açın.",
         "The LodOS app did not answer. Close LodOS and open it again."),
    ):
        if any(k in detail for k in keys):
            return tr if turkish else en
    return "İşlem tamamlanamadı. Yeniden deneyin." if turkish else "That did not work. Try again."


def validate_exe_path(exe: str) -> str:
    """Validate exe path is normalized, NUL-free, and under /sdcard or app storage."""
    if not isinstance(exe, str) or not exe.strip():
        raise BridgeError("executable path is empty")
    if "\0" in exe:
        raise BridgeError("executable path contains NUL byte")
    raw = exe.strip()
    if not raw.startswith("/"):
        raise BridgeError("executable path must be absolute")
    # Reject '..' before normalization as an explicit trust-boundary guard.
    if ".." in raw.split("/"):
        raise BridgeError(f"path traversal rejected: {raw}")
    norm = posixpath.normpath(raw)
    if not any(norm.startswith(prefix) for prefix in ALLOWED_EXE_PREFIXES):
        raise BridgeError(f"exe outside allowed storage roots (/sdcard or app storage): {norm}")
    if norm.endswith("/") or posixpath.basename(norm) in ("", ".", ".."):
        raise BridgeError(f"invalid executable filename: {norm}")
    return norm


def build_bridge_request(
    exe: str,
    profile_payload: dict[str, Any],
    name: str | None = None,
    args: list[str] | None = None,
    source: str = "lodos-gamecenter",
    steam_appid: int = 0,
) -> dict[str, Any]:
    clean_exe = validate_exe_path(exe)
    display_name = (name or "").strip() or posixpath.basename(clean_exe)
    clean_args = [str(a) for a in (args or [])]
    if any("\0" in a for a in clean_args):
        raise BridgeError("argument contains NUL byte")
    req: dict[str, Any] = {
        "source": source,
        "exe": clean_exe,
        "name": display_name,
        "args": clean_args,
        "profile": profile_payload.get("profile", profile_payload),
        "env": profile_payload.get("env", {}),
    }
    if steam_appid > 0:
        req["steam_appid"] = int(steam_appid)
    return req


def send_launch_request(
    request: dict[str, Any],
    socket_path: str | Path = DEFAULT_SOCKET_PATH,
    timeout_s: float = 10.0,
) -> dict[str, Any]:
    sock_str = str(socket_path)
    if not os.path.exists(sock_str):
        raise BridgeError(f"launch bridge socket missing: {sock_str}")
    payload = (json.dumps(request, ensure_ascii=False) + "\n").encode("utf-8")
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(timeout_s)
            sock.connect(sock_str)
            sock.sendall(payload)
            sock.shutdown(socket.SHUT_WR)
            chunks: list[bytes] = []
            while True:
                data = sock.recv(65536)
                if not data:
                    break
                chunks.append(data)
                if b"\n" in data:
                    break
    except OSError as exc:
        raise BridgeError(f"launch bridge connection failed ({sock_str}): {exc}") from exc
    raw = b"".join(chunks).decode("utf-8", errors="replace").strip()
    if not raw:
        raise BridgeError("empty response from host launch bridge")
    try:
        resp = json.loads(raw.splitlines()[0])
    except json.JSONDecodeError as exc:
        raise BridgeError(f"invalid bridge response: {raw}") from exc
    if not isinstance(resp, dict) or not resp.get("ok"):
        err = resp.get("error", "unknown error") if isinstance(resp, dict) else raw
        raise BridgeError(f"host rejected launch: {err}")
    return resp


def send_pin_request(
    name: str,
    kind: str,
    desktop_id: str | None = None,
    steam_appid: int | None = None,
    icon_png: bytes | None = None,
    socket_path: str | Path = DEFAULT_SOCKET_PATH,
) -> dict[str, Any]:
    """Ask the host to pin an app ("app") or Steam game ("game") to the Android home screen."""
    if kind not in ("app", "game"):
        raise BridgeError(f"invalid pin kind: {kind}")
    clean_name = (name or "").strip()
    if not clean_name:
        raise BridgeError("pin name is empty")
    req: dict[str, Any] = {
        "cmd": "pin_android",
        "name": clean_name,
        "kind": kind,
        "desktop_id": desktop_id or "",
        "steam_appid": int(steam_appid or 0),
        "icon_png_b64": base64.b64encode(icon_png).decode("ascii") if icon_png else "",
    }
    return send_launch_request(req, socket_path=socket_path)


def launch_game(
    game: GameRecord,
    profile: GameCenterProfile,
    socket_path: str | Path = DEFAULT_SOCKET_PATH,
) -> dict[str, Any]:
    """Single shared launch code path used by both GUI Başlat/Oyna button and CLI --launch."""
    mapped = profile_to_launch_args(profile)
    req = build_bridge_request(
        exe=game.exe,
        profile_payload=mapped,
        name=game.name,
        args=game.args,
        source="lodos-gamecenter",
        steam_appid=getattr(game, "steam_appid", 0),
    )
    return send_launch_request(req, socket_path=socket_path)


def steam_request(cmd: dict[str, Any], socket_path: str | Path = DEFAULT_SOCKET_PATH, timeout_s: float = 15.0) -> dict[str, Any]:
    return send_launch_request(cmd, socket_path=socket_path, timeout_s=timeout_s)


def steam_status(socket_path: str | Path = DEFAULT_SOCKET_PATH) -> dict[str, Any]:
    return steam_request({"cmd": "steam-status"}, socket_path)


def steam_login(socket_path: str | Path = DEFAULT_SOCKET_PATH) -> dict[str, Any]:
    return steam_request({"cmd": "steam-login"}, socket_path)


def steam_friends(socket_path: str | Path = DEFAULT_SOCKET_PATH) -> dict[str, Any]:
    return steam_request({"cmd": "steam-friends"}, socket_path)


def list_steam(socket_path: str | Path = DEFAULT_SOCKET_PATH) -> list[dict[str, Any]]:
    return steam_request({"cmd": "list-steam"}, socket_path).get("games", [])


def resolve_steam_exe(appid: int, socket_path: str | Path = DEFAULT_SOCKET_PATH) -> str:
    """Executable of an installed Steam game, as the host reports it now."""
    for game in steam_records(list_steam(socket_path)):
        if game.steam_appid == appid and game.installed and game.exe:
            return game.exe
    raise BridgeError(f"Steam game {appid} is not installed")


def list_steam_owned(socket_path: str | Path = DEFAULT_SOCKET_PATH) -> list[dict[str, Any]]:
    return steam_request({"cmd": "list-steam-owned"}, socket_path).get("games", [])


def steam_app_info(appid: int, socket_path: str | Path = DEFAULT_SOCKET_PATH) -> dict[str, Any]:
    return steam_request({"cmd": "steam-app-info", "appid": int(appid)}, socket_path)


def steam_install(appid: int, socket_path: str | Path = DEFAULT_SOCKET_PATH, verify: bool = False) -> dict[str, Any]:
    return steam_request({"cmd": "steam-install", "appid": int(appid), "verify": verify}, socket_path)


def steam_progress(appid: int, socket_path: str | Path = DEFAULT_SOCKET_PATH) -> dict[str, Any]:
    return steam_request({"cmd": "steam-progress", "appid": int(appid)}, socket_path)


def steam_poll_delay(unchanged: int) -> int:
    """Seconds until the owned list is read again, 0 = stop.

    Steam delivers a library in parts after a login, so a list is only final once it stayed the same for a while.
    """
    return 3 if unchanged < 10 else 30 if unchanged < 20 else 0


def steam_records(items: list[dict[str, Any]], default_installed: bool = True) -> list[GameRecord]:
    out = []
    for g in items:
        try:
            appid = int(g["appid"])
            inst = bool(g.get("installed", default_installed))
            out.append(GameRecord(
                id=f"steam:{appid}",
                name=str(g["name"]),
                exe=str(g.get("exe", "")),
                steam_appid=appid,
                capsule_url=str(g.get("capsule_url", "")),
                hero_url=str(g.get("hero_url", "")),
                header_url=str(g.get("header_url", "")),
                installed=inst,
                last_played=int(g.get("last_played", 0) or 0),
            ))
        except (KeyError, TypeError, ValueError):
            continue
    return out


def merged_games(store: GameStore, socket_path: str | Path = DEFAULT_SOCKET_PATH) -> list[GameRecord]:
    """Library games plus installed Steam games; used by CLI --list and launcher merge."""
    try:
        steam = steam_records(list_steam(socket_path), default_installed=True)
    except BridgeError:
        steam = []
    return store.load_games() + steam
