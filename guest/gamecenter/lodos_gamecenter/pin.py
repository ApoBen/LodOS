# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Pin-to-Android helpers (T478): .desktop lookup, icon -> PNG, pin requests."""

from __future__ import annotations

import configparser
import os
from pathlib import Path
import re
import struct
import subprocess

from .bridge import DEFAULT_SOCKET_PATH, BridgeError, send_pin_request

MAX_ANDROID_ICON_PX = 192
_PNG_SIG = b"\x89PNG\r\n\x1a\n"
_ICON_NAME_RE = re.compile(r"[A-Za-z0-9._+-]+")
_DESKTOP_ID_RE = re.compile(r"[A-Za-z0-9._-]+")


class PinError(RuntimeError):
    """Desktop entry or icon could not be resolved, or the pin failed."""


def share_dirs(env: dict[str, str] | None = None, home: Path | None = None) -> list[Path]:
    """XDG share roots in lookup order: user data, XDG_DATA_DIRS, flatpak exports."""
    env = os.environ if env is None else env
    home = home or Path.home()
    user = Path(env.get("XDG_DATA_HOME") or (home / ".local/share"))
    system = [Path(d) for d in (env.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d]
    flatpak = [Path("/var/lib/flatpak/exports/share"), home / ".local/share/flatpak/exports/share"]
    return [user, *system, *flatpak]


def _gio_desktop_path(desktop_id: str) -> str | None:
    try:
        import gi

        gi.require_version("Gio", "2.0")
        from gi.repository import Gio
    except (ImportError, ValueError):
        return None
    try:
        info = Gio.DesktopAppInfo.new(desktop_id)
    except TypeError:  # PyGObject raises instead of returning None for an unknown id
        return None
    return info.get_filename() if info else None


def find_desktop_file(desktop_id: str, shares: list[Path] | None = None) -> Path | None:
    gio_path = _gio_desktop_path(desktop_id)
    if gio_path:
        return Path(gio_path)
    fname = desktop_id if desktop_id.endswith(".desktop") else f"{desktop_id}.desktop"
    for share in shares or share_dirs():
        p = share / "applications" / fname
        if p.is_file():
            return p
    return None


def read_desktop_entry(path: Path) -> tuple[str, str]:
    """Return (Name, Icon) from the [Desktop Entry] group."""
    cp = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        cp.read(path, encoding="utf-8")
    except (OSError, UnicodeDecodeError, configparser.Error) as exc:
        raise PinError(f"cannot read desktop entry {path.name}: {exc}") from exc
    if not cp.has_section("Desktop Entry"):
        raise PinError(f"no [Desktop Entry] section in {path.name}")
    sec = cp["Desktop Entry"]  # keys are lowercased by configparser
    lang = re.split(r"[_.@]", os.environ.get("LC_ALL") or os.environ.get("LANG") or "")[0]
    return (sec.get(f"name[{lang}]") or sec.get("name", "")).strip(), sec.get("icon", "").strip()


def _png_size(data: bytes) -> tuple[int, int] | None:
    if len(data) < 24 or data[:8] != _PNG_SIG:
        return None
    return struct.unpack(">II", data[16:24])


def _gtk_icon_path(icon: str, size: int) -> str | None:
    # Optional GTK lookup; it needs a display, so from a plain shell it returns None.
    try:
        import gi

        gi.require_version("Gdk", "4.0")
        gi.require_version("Gtk", "4.0")
        from gi.repository import Gdk, Gtk

        display = Gdk.Display.get_default()
        if display is None:
            return None
        paint = Gtk.IconTheme.get_for_display(display).lookup_icon(icon, None, size, 1, Gtk.TextDirection.NONE, 0)
        f = paint.get_file()
        return f.get_path() if f else None
    except Exception:  # shortcut: any GTK failure falls back to the hicolor scan
        return None


def _hicolor_icon_path(icon: str, shares: list[Path]) -> Path | None:
    def px(p: Path) -> int:
        m = re.fullmatch(r"(\d+)x\d+", p.parent.parent.name)
        return int(m.group(1)) if m else 0

    pngs: list[Path] = []
    svgs: list[Path] = []
    for share in shares:
        for p in sorted((share / "icons" / "hicolor").glob(f"*/apps/{icon}.*")):
            if p.suffix == ".png":
                pngs.append(p)
            elif p.suffix == ".svg":
                svgs.append(p)
        pix = share / "pixmaps" / f"{icon}.png"
        if pix.is_file():
            pngs.append(pix)
    fit = [p for p in pngs if 0 < px(p) <= MAX_ANDROID_ICON_PX]
    if fit:
        return max(fit, key=px)
    if pngs:
        return min(pngs, key=px)  # too big: scaled down by scale_to_png
    return svgs[0] if svgs else None


def scale_to_png(src: str, size: int) -> bytes | None:
    """Scale an image file into a PNG fitting size x size via GdkPixbuf; None if unavailable."""
    try:
        import gi

        gi.require_version("GdkPixbuf", "2.0")
        from gi.repository import GdkPixbuf
    except (ImportError, ValueError):
        return None
    try:
        pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(src, size, size, True)
        ok, data = pb.save_to_bufferv("png", [], [])
        return bytes(data) if ok else None
    except Exception:  # shortcut: undecodable icon -> no icon sent, upgrade: surface the reason
        return None


def _svg_to_png(src: Path, size: int) -> bytes | None:
    try:
        out = subprocess.run(
            ["rsvg-convert", "-a", "-w", str(size), "-h", str(size), "-f", "png", str(src)],
            capture_output=True, timeout=15, check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    return out.stdout if out.returncode == 0 and _png_size(out.stdout) else None


def resolve_icon_png(icon: str, size: int = MAX_ANDROID_ICON_PX, shares: list[Path] | None = None) -> bytes | None:
    """Icon name or absolute path -> PNG bytes no larger than size; None if it cannot be resolved."""
    if not icon:
        return None
    if os.path.isabs(icon):
        src: Path | None = Path(icon)
    else:
        if not _ICON_NAME_RE.fullmatch(icon):
            return None
        gtk = _gtk_icon_path(icon, size) if shares is None else None  # explicit shares: no system lookup
        src = Path(gtk) if gtk else _hicolor_icon_path(icon, shares or share_dirs())
    if src is None or not src.is_file():
        return None
    if src.suffix.lower() == ".svg":
        return _svg_to_png(src, size) or scale_to_png(str(src), size)  # rsvg-convert is not in the default install
    try:
        data = src.read_bytes()
    except OSError:
        return None
    dims = _png_size(data)
    if dims and max(dims) <= size:
        return data
    return scale_to_png(str(src), size)


def pin_desktop_app(desktop_id: str, socket_path: str | Path = DEFAULT_SOCKET_PATH) -> dict:
    """Pin an installed .desktop application to the Android home screen (kind=app)."""
    if not _DESKTOP_ID_RE.fullmatch(desktop_id):
        raise PinError(f"invalid desktop id: {desktop_id}")
    path = find_desktop_file(desktop_id)
    if path is None:
        raise PinError(f"desktop entry not found: {desktop_id}")
    name, icon = read_desktop_entry(path)
    try:
        return send_pin_request(
            name or desktop_id, "app", desktop_id=desktop_id,
            icon_png=resolve_icon_png(icon), socket_path=socket_path,
        )
    except BridgeError as exc:
        raise PinError(str(exc)) from exc
