# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""GTK4 + libadwaita touch-first Game Center UI and CLI entrypoint."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import sys
import threading
from typing import Any, Callable

from .bridge import (
    BridgeError, DEFAULT_SOCKET_PATH, launch_game, list_steam_owned, merged_games, steam_install, steam_progress,
    validate_exe_path,
)
from .schema import (
    BOX64_PRESETS,
    CONTROLS_PROFILES,
    CPU_CORE_PRESETS,
    DXVK_VERSIONS,
    EMULATORS,
    FEXCORE_PRESETS,
    FPS_CAPS,
    GPU_NAMES,
    GRAPHICS_DRIVERS,
    RESOLUTIONS,
    UPSCALE_MODES,
    VKD3D_VERSIONS,
    VRAM_SIZES,
    WINE_VERSIONS,
    GameCenterProfile,
    apply_setting,
    summarize_profile,
)
from .store import GameRecord, GameStore


def _combo_row(
    Adw: Any,
    Gtk: Any,
    title: str,
    subtitle: str,
    options: list[tuple[Any, str]],
    current_value: Any,
    on_change: Callable[[Any], None],
) -> Any:
    model = Gtk.StringList.new([label for _, label in options])
    row = Adw.ComboRow(title=title, subtitle=subtitle, model=model)
    selected_idx = 0
    for idx, (val, _) in enumerate(options):
        if val == current_value:
            selected_idx = idx
            break
    row.set_selected(selected_idx)
    guard = {"busy": False}

    def _on_selected(combo: Any, _pspec: Any) -> None:
        if guard["busy"]:
            return
        pos = combo.get_selected()
        if 0 <= pos < len(options):
            on_change(options[pos][0])

    row.connect("notify::selected", _on_selected)
    return row


def _switch_row(
    Adw: Any,
    title: str,
    subtitle: str,
    active: bool,
    on_change: Callable[[bool], None],
) -> Any:
    row = Adw.SwitchRow(title=title, subtitle=subtitle)
    row.set_active(bool(active))
    row.connect("notify::active", lambda sw, _p: on_change(bool(sw.get_active())))
    return row


def run_gui(store: GameStore, socket_path: str = DEFAULT_SOCKET_PATH) -> int:
    import gi

    gi.require_version("Gtk", "4.0")
    gi.require_version("Adw", "1")
    from gi.repository import Adw, Gio, GLib, Gtk

    class GameCenterWindow(Adw.ApplicationWindow):
        def __init__(self, app: Adw.Application) -> None:
            super().__init__(application=app, title="Game Center")
            self.set_default_size(390, 760)
            self._store = store
            self._socket_path = socket_path
            self._selected_game: GameRecord | None = None

            self._toast_overlay = Adw.ToastOverlay()
            self._nav = Adw.NavigationView()
            self._toast_overlay.set_child(self._nav)
            self.set_content(self._toast_overlay)

            self._library_list: Any = None
            self._steam_list: Any = None
            self._steam_hint: Any = None
            self._steam_owned: list[dict] = []
            self._steam_checked = False
            self._steam_games: list[GameRecord] = []
            self._library_stack: Any = None
            self._build_library_page()

        def _toast(self, message: str) -> None:
            self._toast_overlay.add_toast(Adw.Toast(title=message))

        def _build_library_page(self) -> None:
            header = Adw.HeaderBar()
            add_btn = Gtk.Button(icon_name="list-add-symbolic", tooltip_text="Oyun Ekle (.exe)")
            add_btn.connect("clicked", lambda _b: self._pick_exe())
            header.pack_end(add_btn)

            toolbar = Adw.ToolbarView()
            toolbar.add_top_bar(header)

            self._library_stack = Gtk.Stack()
            empty_btn = Gtk.Button(label="Oyun Ekle (.exe)")
            empty_btn.add_css_class("suggested-action")
            empty_btn.add_css_class("pill")
            empty_btn.set_halign(Gtk.Align.CENTER)
            empty_btn.connect("clicked", lambda _b: self._pick_exe())

            empty_page = Adw.StatusPage(
                icon_name="input-gaming-symbolic",
                title="Kütüphane Boş",
                description="/sdcard altından bir Windows .exe oyunu seçin.",
                child=empty_btn,
            )
            self._library_stack.add_named(empty_page, "empty")

            self._library_list = Gtk.ListBox()
            self._library_list.add_css_class("boxed-list")
            self._library_list.set_selection_mode(Gtk.SelectionMode.NONE)

            clamp = Adw.Clamp(maximum_size=600)
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
            box.set_margin_top(16)
            box.set_margin_bottom(16)
            box.set_margin_start(16)
            box.set_margin_end(16)
            box.append(self._library_list)
            steam_title = Gtk.Label(label="Steam", xalign=0)
            steam_title.add_css_class("heading")
            self._steam_hint = Gtk.Label(
                label="Steam girişi: Android uygulamasında Steam'e giriş yapın", wrap=True, xalign=0, visible=False
            )
            self._steam_hint.add_css_class("dim-label")
            self._steam_list = Gtk.ListBox()
            self._steam_list.add_css_class("boxed-list")
            self._steam_list.set_selection_mode(Gtk.SelectionMode.NONE)
            box.append(steam_title)
            box.append(self._steam_hint)
            box.append(self._steam_list)
            clamp.set_child(box)

            scrolled = Gtk.ScrolledWindow()
            scrolled.set_child(clamp)
            self._library_stack.add_named(scrolled, "list")

            toolbar.set_content(self._library_stack)
            page = Adw.NavigationPage(title="Game Center", tag="library", child=toolbar)
            self._nav.add(page)
            self._refresh_library()
            self._fetch_steam()

        def _fetch_steam(self) -> None:
            def _worker() -> None:
                try:
                    owned = list_steam_owned(self._socket_path)
                    inst = [g for g in merged_games(self._store, self._socket_path) if g.steam_appid]
                except BridgeError:
                    owned, inst = None, []
                GLib.idle_add(self._on_steam, owned, inst)

            threading.Thread(target=_worker, daemon=True).start()

        def _on_steam(self, owned: list[dict] | None, inst: list[GameRecord]) -> bool:
            self._steam_checked = True
            self._steam_games = inst
            self._steam_owned = owned or []
            self._steam_hint.set_visible(owned is None)
            self._refresh_library()
            return False

        def _refresh_library(self) -> None:
            self._store.ensure_preseeded_hades()
            while True:
                child = self._library_list.get_first_child()
                if child is None:
                    break
                self._library_list.remove(child)

            games = self._store.load_games() + self._steam_games
            self._render_steam_owned()
            if not games and not self._steam_checked:
                self._library_stack.set_visible_child_name("empty")
                return

            self._library_stack.set_visible_child_name("list")
            profiles = self._store.load_profiles()
            for game in games:
                prof = profiles.get(game.id, GameCenterProfile())
                row = Adw.ActionRow(
                    title=GLib.markup_escape_text(game.name),
                    subtitle=GLib.markup_escape_text(f"{Path(game.exe).name} · {summarize_profile(prof)}"),
                    activatable=True,
                )
                row.set_size_request(-1, 64)
                row.add_prefix(Gtk.Image.new_from_icon_name("input-gaming-symbolic"))
                if game.steam_appid:
                    badge = Gtk.Label(label="Steam")
                    badge.add_css_class("accent")
                    row.add_suffix(badge)
                row.add_suffix(Gtk.Image.new_from_icon_name("go-next-symbolic"))
                row.connect("activated", lambda _r, g=game: self._open_game_page(g))
                self._library_list.append(row)

        def _render_steam_owned(self) -> None:
            while (child := self._steam_list.get_first_child()) is not None:
                self._steam_list.remove(child)
            have = {g.steam_appid for g in self._steam_games}
            for item in self._steam_owned:
                appid = item.get("appid")
                if not isinstance(appid, int) or appid in have:
                    continue
                row = Adw.ActionRow(title=GLib.markup_escape_text(str(item.get("name", appid))), subtitle="Kurulu değil")
                btn = Gtk.Button(label="Kur", valign=Gtk.Align.CENTER)
                btn.add_css_class("suggested-action")
                btn.connect("clicked", lambda b, a=appid, r=row: self._install_steam(a, b, r))
                row.add_suffix(btn)
                self._steam_list.append(row)

        def _install_steam(self, appid: int, button: Any, row: Any) -> None:
            button.set_sensitive(False)
            row.set_subtitle("Başlıyor…")
            busy = {"b": False}

            def _poll_worker() -> None:
                try:
                    r = steam_progress(appid, self._socket_path)
                    err = None
                except BridgeError as exc:
                    r, err = {}, str(exc)
                GLib.idle_add(_poll_done, r, err)

            def _poll_done(r: dict, err: str | None) -> bool:
                busy["b"] = False
                if err:
                    row.set_subtitle(GLib.markup_escape_text(err))
                    button.set_sensitive(True)
                    busy["stop"] = True
                elif r.get("done"):
                    self._fetch_steam()
                    busy["stop"] = True
                else:
                    row.set_subtitle(f"İndiriliyor %{int(float(r.get('progress', 0)) * 100)}")
                return False

            def _tick() -> bool:
                if busy.get("stop"):
                    return False
                if not busy["b"]:
                    busy["b"] = True
                    threading.Thread(target=_poll_worker, daemon=True).start()
                return True

            def _start_worker() -> None:
                try:
                    steam_install(appid, self._socket_path)
                    err = None
                except BridgeError as exc:
                    err = str(exc)
                GLib.idle_add(_started, err)

            def _started(err: str | None) -> bool:
                if err:
                    row.set_subtitle(GLib.markup_escape_text(err))
                    button.set_sensitive(True)
                else:
                    GLib.timeout_add_seconds(2, _tick)
                return False

            threading.Thread(target=_start_worker, daemon=True).start()

        def _pick_exe(self) -> None:
            dialog = Gtk.FileDialog(title="Windows .exe Seç")
            flt = Gtk.FileFilter()
            flt.set_name("Windows Executables (*.exe)")
            flt.add_pattern("*.exe")
            flt.add_pattern("*.EXE")
            filters = Gio.ListStore.new(Gtk.FileFilter)
            filters.append(flt)
            dialog.set_filters(filters)
            dialog.set_default_filter(flt)
            if Path("/sdcard").is_dir():
                dialog.set_initial_folder(Gio.File.new_for_path("/sdcard"))
            dialog.open(self, None, self._on_exe_picked)

        def _on_exe_picked(self, dialog: Any, result: Any) -> None:
            try:
                gfile = dialog.open_finish(result)
            except GLib.Error:
                return
            if gfile is None:
                return
            path = gfile.get_path()
            if not path:
                self._toast("Seçilen dosya yolu okunamadı")
                return
            try:
                clean = validate_exe_path(path)
                game = self._store.add_game(clean)
            except Exception as exc:
                self._toast(str(exc))
                return
            self._refresh_library()
            self._open_game_page(game)

        def _open_game_page(self, game: GameRecord) -> None:
            self._selected_game = game
            prof = self._store.get_profile(game.id)

            header = Adw.HeaderBar()
            toolbar = Adw.ToolbarView()
            toolbar.add_top_bar(header)

            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
            outer.set_margin_top(16)
            outer.set_margin_bottom(24)
            outer.set_margin_start(16)
            outer.set_margin_end(16)

            summary_label = Gtk.Label(label=summarize_profile(prof), wrap=True)
            summary_label.add_css_class("dim-label")
            summary_label.set_halign(Gtk.Align.CENTER)

            status = Adw.StatusPage(
                icon_name="input-gaming-symbolic",
                title=game.name,
                description=game.exe,
            )
            status.set_vexpand(False)
            outer.append(status)
            outer.append(summary_label)

            launch_btn = Gtk.Button(label="Başlat")
            launch_btn.add_css_class("suggested-action")
            launch_btn.add_css_class("pill")
            launch_btn.set_size_request(-1, 52)
            launch_btn.connect("clicked", lambda _b: self._trigger_launch(game, launch_btn))
            outer.append(launch_btn)

            actions_group = Adw.PreferencesGroup()
            settings_row = Adw.ActionRow(
                title="Oyun Ayarları",
                subtitle=GLib.markup_escape_text(summarize_profile(prof)),
                activatable=True,
            )
            settings_row.add_prefix(Gtk.Image.new_from_icon_name("emblem-system-symbolic"))
            settings_row.add_suffix(Gtk.Image.new_from_icon_name("go-next-symbolic"))
            settings_row.connect(
                "activated",
                lambda _r: self._open_settings_page(game, settings_row, summary_label),
            )
            actions_group.add(settings_row)

            remove_row = Adw.ActionRow(title="Kütüphaneden Kaldır", activatable=True)
            remove_row.add_prefix(Gtk.Image.new_from_icon_name("user-trash-symbolic"))
            remove_row.add_css_class("error")
            remove_row.connect("activated", lambda _r: self._remove_game(game))
            if not game.steam_appid:
                actions_group.add(remove_row)
            outer.append(actions_group)

            clamp = Adw.Clamp(maximum_size=600, child=outer)
            scrolled = Gtk.ScrolledWindow(child=clamp)
            toolbar.set_content(scrolled)

            nav_page = Adw.NavigationPage(title=game.name, tag=f"game-{game.id}", child=toolbar)
            self._nav.push(nav_page)

        def _trigger_launch(self, game: GameRecord, button: Any) -> None:
            button.set_sensitive(False)
            prof = self._store.get_profile(game.id)

            def _worker() -> None:
                err: str | None = None
                try:
                    launch_game(game, prof, socket_path=self._socket_path)
                except Exception as exc:
                    err = str(exc)

                def _done() -> bool:
                    button.set_sensitive(True)
                    self._toast(err if err else f"{game.name} başlatılıyor…")
                    return False

                GLib.idle_add(_done)

            threading.Thread(target=_worker, daemon=True).start()

        def _remove_game(self, game: GameRecord) -> None:
            self._store.remove_game(game.id)
            self._nav.pop()
            self._refresh_library()

        def _open_settings_page(self, game: GameRecord, settings_row: Any, summary_label: Any) -> None:
            state = {"profile": self._store.get_profile(game.id)}
            fex_row_ref: dict[str, Any] = {}
            box64_row_ref: dict[str, Any] = {}
            vpad_profile_ref: dict[str, Any] = {}

            def update(key: str, value: Any) -> None:
                state["profile"] = apply_setting(state["profile"], key, value)
                self._store.save_profile(game.id, state["profile"])
                summary = summarize_profile(state["profile"])
                settings_row.set_subtitle(GLib.markup_escape_text(summary))
                summary_label.set_label(summary)
                self._refresh_library()
                if key == "emulator":
                    is_fex = state["profile"].emulator == "FEXCore"
                    if "row" in fex_row_ref:
                        fex_row_ref["row"].set_visible(is_fex)
                    if "row" in box64_row_ref:
                        box64_row_ref["row"].set_visible(not is_fex)
                if key == "showControls" and "row" in vpad_profile_ref:
                    vpad_profile_ref["row"].set_sensitive(state["profile"].showControls)

            p = state["profile"]
            prefs = Adw.PreferencesPage()

            # 1. Grafik
            grafik = Adw.PreferencesGroup(title="Grafik")
            grafik.add(_combo_row(
                Adw, Gtk, "Çözünürlük", "Oyun penceresi çözünürlüğü",
                [(r, r) for r in RESOLUTIONS], p.resolution,
                lambda v: update("resolution", v),
            ))
            grafik.add(_switch_row(
                Adw, "MangoHud", "FPS, GPU, CPU ve sıcaklık göstergesi",
                p.mangohud, lambda v: update("mangohud", v),
            ))
            grafik.add(_combo_row(
                Adw, Gtk, "FPS Limiti", "Kare hızı sınırı",
                [(v, "Sınırsız" if v == 0 else f"{v} FPS") for v in FPS_CAPS], p.fpsCap,
                lambda v: update("fpsCap", v),
            ))
            grafik.add(_combo_row(
                Adw, Gtk, "Ölçekleme", "VulkanRenderer görüntü ölçekleme",
                [("blit", "Blit (Doğal)"), ("fsr", "FSR 1.0")], p.upscaleMode,
                lambda v: update("upscaleMode", v),
            ))
            grafik.add(_combo_row(
                Adw, Gtk, "GPU Sürücüsü", "Mali sistem Vulkan sarmalayıcısı",
                [(d, d) for d in GRAPHICS_DRIVERS], p.graphicsDriver,
                lambda v: update("graphicsDriver", v),
            ))
            grafik.add(_combo_row(
                Adw, Gtk, "DXVK Sürümü", "Direct3D 9/10/11 -> Vulkan",
                [(v, "Yok (Yerleşik)" if v == "none" else v) for v in DXVK_VERSIONS], p.dxvkVersion,
                lambda v: update("dxvkVersion", v),
            ))
            grafik.add(_combo_row(
                Adw, Gtk, "VKD3D Sürümü", "Direct3D 12 -> Vulkan",
                [(v, "Yok" if v == "none" else v) for v in VKD3D_VERSIONS], p.vkd3dVersion,
                lambda v: update("vkd3dVersion", v),
            ))
            grafik.add(_combo_row(
                Adw, Gtk, "VRAM Limiti", "Raporlanan video belleği sınırı",
                [(v, "Varsayılan" if v == "0" else f"{v} MB") for v in VRAM_SIZES], p.videoMemorySize,
                lambda v: update("videoMemorySize", v),
            ))
            grafik.add(_combo_row(
                Adw, Gtk, "GPU Model Spoof", "Oyuna bildirilen ekran kartı kimliği",
                [(g, "Cihaz GPU'su" if g == "Device" else g) for g in GPU_NAMES], p.gpuName,
                lambda v: update("gpuName", v),
            ))
            prefs.add(grafik)

            # 2. Uyumluluk
            compat = Adw.PreferencesGroup(title="Uyumluluk")
            compat.add(_combo_row(
                Adw, Gtk, "Proton / Wine ARM64EC", "Kurulu çalışma zamanı",
                [(w, w) for w in WINE_VERSIONS], p.wineVersion,
                lambda v: update("wineVersion", v),
            ))
            compat.add(_combo_row(
                Adw, Gtk, "CPU Çevirici", "ARM64EC x86_64/x86 öykünücü",
                [(e, e) for e in EMULATORS], p.emulator,
                lambda v: update("emulator", v),
            ))
            fex_row = _combo_row(
                Adw, Gtk, "FEXCore Ön Ayarı", "FEXCore bellek/hız profili",
                [(x, x.title()) for x in FEXCORE_PRESETS], p.fexcorePreset,
                lambda v: update("fexcorePreset", v),
            )
            fex_row.set_visible(p.emulator == "FEXCore")
            fex_row_ref["row"] = fex_row
            compat.add(fex_row)

            box_row = _combo_row(
                Adw, Gtk, "Box64 Ön Ayarı", "WoW64 Box64 dynarec profili",
                [(x, x.replace("_", " ").title()) for x in BOX64_PRESETS], p.box64Preset,
                lambda v: update("box64Preset", v),
            )
            box_row.set_visible(p.emulator == "Box64")
            box64_row_ref["row"] = box_row
            compat.add(box_row)

            compat.add(_combo_row(
                Adw, Gtk, "CPU Çekirdek Limiti", "İşlemci çekirdeği benzeşimi",
                CPU_CORE_PRESETS, p.cpuList,
                lambda v: update("cpuList", v),
            ))
            prefs.add(compat)

            # 3. Input
            inp = Adw.PreferencesGroup(title="Input")
            inp.add(_switch_row(
                Adw, "Sanal Kontrolcü (VPad)", "Dokunmatik oyun kumandası katmanı",
                p.showControls, lambda v: update("showControls", v),
            ))
            vpad_row = _combo_row(
                Adw, Gtk, "VPad Düzeni", "Yerleşik kontrolcü profili",
                CONTROLS_PROFILES, p.controlsProfileId,
                lambda v: update("controlsProfileId", v),
            )
            vpad_row.set_sensitive(p.showControls)
            vpad_profile_ref["row"] = vpad_row
            inp.add(vpad_row)
            prefs.add(inp)

            header = Adw.HeaderBar()
            toolbar = Adw.ToolbarView(content=prefs)
            toolbar.add_top_bar(header)
            nav_page = Adw.NavigationPage(title=f"{game.name} · Ayarlar", tag=f"settings-{game.id}", child=toolbar)
            self._nav.push(nav_page)

    class GameCenterApp(Adw.Application):
        def __init__(self) -> None:
            super().__init__(application_id="org.lodos.GameCenter")
            self._win: GameCenterWindow | None = None

        def do_activate(self) -> None:
            if self._win is None:
                self._win = GameCenterWindow(self)
            self._win.present()

    app = GameCenterApp()
    return app.run(None)


def run_cli(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="lodos-gamecenter", description="LodOS Game Center")
    parser.add_argument("--config-dir", default=None, help="Override config directory")
    parser.add_argument("--socket", default=DEFAULT_SOCKET_PATH, help="Host launch bridge socket path")
    parser.add_argument("--add-exe", default=None, help="Add executable path to library")
    parser.add_argument("--name", default=None, help="Display name when adding executable")
    parser.add_argument("--list", action="store_true", help="List library games")
    parser.add_argument("--set", dest="set_game", default=None, help="Game id/name for setting updates")
    parser.add_argument("--launch", dest="launch_game_name", default=None, help="Launch game via host bridge")
    parser.add_argument("assignments", nargs="*", help="key=value profile updates for --set")
    args = parser.parse_args(argv)

    store = GameStore(args.config_dir)
    store.ensure_preseeded_hades()

    if args.add_exe:
        clean = validate_exe_path(args.add_exe)
        game = store.add_game(clean, name=args.name)
        print(f"ADDED {game.id} {game.name}")

    if args.list:
        for game in merged_games(store, args.socket):
            prof = store.get_profile(game.id)
            print(f"{game.id}\t{game.name}\t{game.exe}\t{summarize_profile(prof)}")

    if args.set_game:
        if not args.assignments:
            parser.error("--set requires one or more key=value arguments")
        game, prof = store.set_profile_values(args.set_game, args.assignments)
        print(f"UPDATED {game.id} {summarize_profile(prof)}")

    if args.launch_game_name:
        q = args.launch_game_name.strip().lower()
        game = store.find_game(q) or next((g for g in merged_games(store, args.socket) if q in (g.id, g.name.lower())), None)
        if game is None:
            print(f"game not found: {args.launch_game_name}", file=sys.stderr)
            return 1
        prof = store.get_profile(game.id)
        try:
            resp = launch_game(game, prof, socket_path=args.socket)
        except BridgeError as exc:
            print(f"launch failed: {exc}", file=sys.stderr)
            return 1
        print(f"LAUNCHED {game.id} ok={resp.get('ok')}")
        return 0

    if args.add_exe or args.list or args.set_game:
        return 0

    return run_gui(store, socket_path=args.socket)


def main(argv: list[str] | None = None) -> int:
    return run_cli(argv)
