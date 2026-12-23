# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""GTK4 + libadwaita Steam-mobile-styled Game Center UI and CLI entrypoint."""

from __future__ import annotations

import argparse
import concurrent.futures
import os
from pathlib import Path
import sys
import threading
from typing import Any, Callable

from .bridge import (
    BridgeError,
    user_message,
    DEFAULT_SOCKET_PATH,
    launch_game,
    list_steam_owned,
    merged_games,
    send_pin_request,
    steam_app_info,
    steam_install,
    steam_poll_delay,
    steam_login,
    steam_progress,
    steam_records,
    steam_status,
    validate_exe_path,
)
from .covers import (
    DEFAULT_CACHE_DIR,
    CoverCache,
    capsule_candidate_urls,
    filter_and_sort_games,
    format_size,
    hero_candidate_urls,
)
from .desktop_entry import write_game_desktop_entry
from .pin import scale_to_png
from .schema import (
    BOX64_PRESETS,
    CONTROLS_PROFILES,
    CPU_CORE_PRESETS,
    DXVK_VERSIONS,
    EMULATORS,
    FEXCORE_PRESETS,
    FPS_CAPS,
    GPU_NAMES,
    RESOLUTIONS,
    VKD3D_VERSIONS,
    VULKAN_DRIVERS,
    VRAM_SIZES,
    WINE_VERSIONS,
    GameCenterProfile,
    apply_setting,
    summarize_profile,
)
from .store import GameRecord, GameStore

_STEAM_CSS = """
window, .steam-page {
    background-color: #1b2838;
    color: #e5e7eb;
}
.steam-header {
    background-color: #171a21;
    border-bottom: 1px solid rgba(255, 255, 255, 0.06);
    min-height: 50px;
}
.steam-title {
    font-weight: 800;
    font-size: 15px;
    letter-spacing: 1.6px;
    color: #f3f4f6;
}
.steam-avatar-btn {
    padding: 0;
    border-radius: 999px;
    background: transparent;
}
.steam-avatar-img {
    border-radius: 999px;
    background-color: #2a475e;
}
.steam-search {
    background-color: #243447;
    color: #f3f4f6;
    border-radius: 4px;
    border: 1px solid rgba(102, 192, 244, 0.16);
    min-height: 40px;
}
.steam-sort-label {
    color: #8f98a0;
    font-size: 12px;
    font-weight: 700;
    letter-spacing: 0.6px;
}
.steam-sort-dropdown > button {
    background-color: #1a9fff;
    background-image: none;
    color: #ffffff;
    font-weight: 700;
    border-radius: 4px;
    border: none;
    min-height: 36px;
}
.steam-filter-btn {
    background-color: #17222f;
    background-image: none;
    color: #8f98a0;
    border-radius: 14px;
    border: 1px solid rgba(255, 255, 255, 0.08);
    padding: 4px 12px;
    min-height: 28px;
    font-size: 12px;
    font-weight: 600;
}
.steam-filter-btn.active {
    background-color: #2a475e;
    color: #66c0f4;
    border-color: #1a9fff;
}
.steam-grid {
    background-color: transparent;
}
.steam-grid > child {
    padding: 0;
    margin: 0;
    background-color: transparent;
}
.steam-grid > child:selected,
.steam-grid > child:hover {
    background-color: transparent;
}
.steam-cover-card {
    background-color: #223042;
    border-radius: 4px;
    border: 1px solid rgba(255, 255, 255, 0.06);
}
.steam-cover-fallback {
    color: #c7d5e0;
    font-size: 12px;
    font-weight: 700;
    padding: 8px;
}
.steam-installed-badge {
    background-color: rgba(23, 26, 33, 0.85);
    color: #a4d007;
    border-radius: 4px;
    padding: 2px 5px;
    font-size: 10px;
    font-weight: 700;
}
.steam-cover-progress trough {
    min-height: 4px;
    background-color: rgba(0, 0, 0, 0.6);
}
.steam-cover-progress progress {
    min-height: 4px;
    background-color: #1a9fff;
}
.steam-login-card {
    background-color: #17222f;
    border: 1px solid rgba(102, 192, 244, 0.25);
    border-radius: 8px;
    padding: 14px;
}
.steam-primary-btn {
    background-color: #1a9fff;
    background-image: none;
    color: #ffffff;
    font-weight: 700;
    border-radius: 6px;
}
.steam-play-btn {
    background-color: #5c7e10;
    background-image: none;
    color: #ffffff;
    font-weight: 800;
    border-radius: 6px;
}
.steam-hero-box {
    background-color: #171a21;
    border-radius: 8px;
}
.steam-hero-scrim {
    background: linear-gradient(to top, rgba(23, 26, 33, 0.96) 0%, rgba(23, 26, 33, 0.55) 55%, rgba(23, 26, 33, 0.1) 100%);
}
.steam-hero-title {
    color: #ffffff;
    font-size: 20px;
    font-weight: 800;
}
.steam-hero-sub {
    color: #9eb4c8;
    font-size: 13px;
}
.steam-bottom-bar {
    background-color: #171a21;
    border-top: 1px solid rgba(255, 255, 255, 0.08);
    min-height: 54px;
}
.steam-nav-btn {
    background: transparent;
    background-image: none;
    color: #8f98a0;
    border: none;
    padding: 6px 8px;
}
.steam-nav-btn.active {
    color: #1a9fff;
}
.steam-nav-lbl {
    font-size: 11px;
    font-weight: 600;
}
"""


def _nav_tab_button(Gtk: Any, icon_name: str, label: str) -> Any:
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
    box.set_halign(Gtk.Align.CENTER)
    box.set_valign(Gtk.Align.CENTER)
    img = Gtk.Image.new_from_icon_name(icon_name)
    img.set_pixel_size(18)
    lbl = Gtk.Label(label=label)
    lbl.add_css_class("steam-nav-lbl")
    lbl.set_ellipsize(3)
    box.append(img)
    box.append(lbl)
    btn = Gtk.Button(child=box, tooltip_text=label)
    btn.add_css_class("steam-nav-btn")
    return btn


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
    from gi.repository import Adw, Gdk, GdkPixbuf, Gio, GLib, GObject, Gtk

    provider = Gtk.CssProvider()
    provider.load_from_data(_STEAM_CSS.encode("utf-8"))
    display = Gdk.Display.get_default()
    if display is not None:
        Gtk.StyleContext.add_provider_for_display(
            display, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

    class GameItem(GObject.Object):
        def __init__(self, game: GameRecord) -> None:
            super().__init__()
            self.game = game

    class GameCenterWindow(Adw.ApplicationWindow):
        def __init__(self, app: Adw.Application) -> None:
            super().__init__(application=app, title="Game Center")
            self.set_default_size(390, 760)
            self._store = store
            self._socket_path = socket_path
            self._covers = CoverCache()
            self._textures: dict[str, Any] = {}
            # Cover JPEG decode off the main thread: decoding in grid bind stalled scrolling 100-200 ms.
            self._decode_pool = concurrent.futures.ThreadPoolExecutor(max_workers=2)
            self._downloads: dict[int, float] = {}  # appid -> progress 0..1

            self._steam_logged_in: bool | None = None
            self._steam_persona: str = ""
            self._steam_avatar_url: str = ""
            self._steam_owned: list[GameRecord] = []
            self._last_owned_logged: int = -1
            self._owned_unchanged: int = 0
            self._search_query: str = ""
            self._filter_mode: str = "all"
            self._sort_mode: str = "recent"
            self._poll_scheduled: bool = False
            self._detail_refresh_cb: Callable[[], None] | None = None

            self._toast_overlay = Adw.ToastOverlay()
            self._nav = Adw.NavigationView()
            self._toast_overlay.set_child(self._nav)
            self.set_content(self._toast_overlay)

            self._grid_store = Gio.ListStore.new(GameItem)
            self._steam_login_card: Any = None
            self._steam_login_btn: Any = None
            self._avatar_pic: Any = None
            self._avatar_icon: Any = None
            self._avatar_stack: Any = None
            self._filter_btns: dict[str, Any] = {}
            self._empty_box: Any = None
            self._grid_scroll: Any = None
            self._nav_lib_btn: Any = None
            self._nav_inst_btn: Any = None
            self._build_library_page()

        def _toast(self, message: str) -> None:
            self._toast_overlay.add_toast(Adw.Toast(title=message))

        def _texture_for_path(self, key: str, path: Path | None, width: int = 240, height: int = 360) -> Any:
            if path is None:
                return None
            if key in self._textures:
                return self._textures[key]
            try:
                if width > 0 and height > 0:
                    pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(path), width, height, True)
                    tex = Gdk.Texture.new_for_pixbuf(pb)
                else:
                    tex = Gdk.Texture.new_from_filename(str(path))
            except GLib.Error:
                return None
            if len(self._textures) > 250:
                self._textures.clear()
            self._textures[key] = tex
            return tex

        def _texture_async(self, key: str, path: Path, done: Callable[[Any], None], width: int = 240, height: int = 360) -> None:
            if key in self._textures:
                done(self._textures[key])
                return

            def _decode() -> None:
                try:
                    pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(path), width, height, True)
                except GLib.Error:
                    pb = None

                def _apply() -> bool:
                    tex = None
                    if pb is not None:
                        tex = self._textures.get(key) or Gdk.Texture.new_for_pixbuf(pb)
                        if len(self._textures) > 250:
                            self._textures.clear()
                        self._textures[key] = tex
                    done(tex)
                    return False

                GLib.idle_add(_apply)

            self._decode_pool.submit(_decode)

        def _set_card_cover(self, card: Any, target_id: str, tex: Any) -> None:
            if tex is not None and getattr(card, "_bound_id", None) == target_id:
                card._pic.set_paintable(tex)
                card._fallback.set_visible(False)

        def _build_library_page(self) -> None:
            header = Adw.HeaderBar()
            header.add_css_class("steam-header")
            header.set_centering_policy(Adw.CenteringPolicy.STRICT)

            title_lbl = Gtk.Label(label="KÜTÜPHANE")
            title_lbl.add_css_class("steam-title")
            header.set_title_widget(title_lbl)

            self._avatar_stack = Gtk.Stack()
            self._avatar_icon = Gtk.Image.new_from_icon_name("avatar-default-symbolic")
            self._avatar_icon.set_pixel_size(28)
            self._avatar_pic = Gtk.Image()
            self._avatar_pic.set_pixel_size(42)
            self._avatar_pic.set_size_request(42, 42)
            self._avatar_pic.set_overflow(Gtk.Overflow.HIDDEN)
            self._avatar_pic.add_css_class("steam-avatar-img")
            self._avatar_stack.add_named(self._avatar_icon, "icon")
            self._avatar_stack.add_named(self._avatar_pic, "img")
            self._avatar_stack.set_visible_child_name("icon")

            avatar_btn = Gtk.Button(child=self._avatar_stack, tooltip_text="Steam Hesabı")
            avatar_btn.set_size_request(44, 44)
            avatar_btn.add_css_class("steam-avatar-btn")
            avatar_btn.connect("clicked", lambda _b: self._on_avatar_clicked())
            header.pack_end(avatar_btn)

            toolbar = Adw.ToolbarView()
            toolbar.add_css_class("steam-page")
            toolbar.add_top_bar(header)

            root_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
            root_box.add_css_class("steam-page")

            controls = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            controls.set_margin_top(10)
            controls.set_margin_bottom(8)
            controls.set_margin_start(12)
            controls.set_margin_end(12)

            search = Gtk.SearchEntry(placeholder_text="Oyun ara…")
            search.add_css_class("steam-search")
            # Keep OSK closed on initial open; focus search only when the user taps it.
            search.set_can_focus(False)
            search_click = Gtk.GestureClick()
            search_click.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
            search_click.connect("pressed", lambda *_a: (search.set_can_focus(True), search.grab_focus()))
            search.add_controller(search_click)
            search.connect("search-changed", self._on_search_changed)
            controls.append(search)

            sort_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            sort_lbl = Gtk.Label(label="SIRALA:")
            sort_lbl.add_css_class("steam-sort-label")
            sort_row.append(sort_lbl)

            sort_model = Gtk.StringList.new(["Son oynanan", "A-Z", "Kurulu"])
            sort_dd = Gtk.DropDown(model=sort_model)
            sort_dd.set_hexpand(True)
            sort_dd.add_css_class("steam-sort-dropdown")
            sort_dd.connect("notify::selected", self._on_sort_changed)
            sort_row.append(sort_dd)
            controls.append(sort_row)

            filter_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            for key, label in (("all", "Tümü"), ("installed", "Kurulu"), ("not_installed", "Kurulu değil")):
                btn = Gtk.Button(label=label)
                btn.add_css_class("steam-filter-btn")
                if key == self._filter_mode:
                    btn.add_css_class("active")
                btn.connect("clicked", lambda _b, k=key: self._set_filter(k))
                self._filter_btns[key] = btn
                filter_row.append(btn)
            controls.append(filter_row)

            # Shown whenever Steam is not logged in
            self._steam_login_card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10, visible=False)
            self._steam_login_card.add_css_class("steam-login-card")
            login_text = Gtk.Label(label="Steam kütüphanesi için giriş yapın", xalign=0, hexpand=True)
            login_text.set_ellipsize(3)  # PANGO_ELLIPSIZE_END
            self._steam_login_btn = Gtk.Button(label="Steam'e giriş yap")
            self._steam_login_btn.add_css_class("steam-primary-btn")
            self._steam_login_btn.connect("clicked", lambda _b: self._open_steam_login())
            self._steam_login_card.append(login_text)
            self._steam_login_card.append(self._steam_login_btn)
            controls.append(self._steam_login_card)

            root_box.append(controls)

            factory = Gtk.SignalListItemFactory()
            factory.connect("setup", self._on_grid_setup)
            factory.connect("bind", self._on_grid_bind)
            factory.connect("unbind", self._on_grid_unbind)

            selection = Gtk.NoSelection.new(self._grid_store)
            grid = Gtk.GridView(model=selection, factory=factory)
            grid.set_min_columns(3)
            grid.set_max_columns(3)
            grid.set_single_click_activate(True)
            grid.add_css_class("steam-grid")
            grid.set_margin_start(10)
            grid.set_margin_end(10)
            grid.set_margin_bottom(12)
            grid.connect("activate", self._on_grid_activate)

            self._grid_scroll = Gtk.ScrolledWindow(vexpand=True, hexpand=True)
            self._grid_scroll.set_child(grid)
            root_box.append(self._grid_scroll)

            self._empty_box = Adw.StatusPage(
                icon_name="input-gaming-symbolic",
                title="Oyun bulunamadı",
                description="Arama/filtreyi temizleyin veya + ile .exe ekleyin.",
                visible=False,
                vexpand=True,
            )
            root_box.append(self._empty_box)

            bottom_bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, homogeneous=True)
            bottom_bar.add_css_class("steam-bottom-bar")
            self._nav_lib_btn = _nav_tab_button(Gtk, "view-grid-symbolic", "Kütüphane")
            self._nav_lib_btn.add_css_class("active")
            self._nav_lib_btn.connect("clicked", lambda _b: self._set_filter("all"))

            self._nav_inst_btn = _nav_tab_button(Gtk, "folder-download-symbolic", "İndirmeler")
            self._nav_inst_btn.connect("clicked", lambda _b: self._set_filter("installed"))

            nav_add_btn = _nav_tab_button(Gtk, "list-add-symbolic", "Ekle")
            nav_add_btn.connect("clicked", lambda _b: self._pick_exe())

            bottom_bar.append(self._nav_lib_btn)
            bottom_bar.append(self._nav_inst_btn)
            bottom_bar.append(nav_add_btn)
            toolbar.add_bottom_bar(bottom_bar)

            toolbar.set_content(root_box)
            page = Adw.NavigationPage(title="Kütüphane", tag="library", child=toolbar)
            self._nav.add(page)

            self._refresh_library()
            self._fetch_steam()

        def _on_search_changed(self, entry: Any) -> None:
            self._search_query = entry.get_text()
            self._refresh_library()

        def _on_sort_changed(self, dropdown: Any, _pspec: Any) -> None:
            idx = dropdown.get_selected()
            self._sort_mode = ("recent", "az", "installed")[idx] if 0 <= idx < 3 else "recent"
            self._refresh_library()

        def _set_filter(self, key: str) -> None:
            self._filter_mode = key
            for k, btn in self._filter_btns.items():
                if k == key:
                    btn.add_css_class("active")
                else:
                    btn.remove_css_class("active")
            if self._nav_lib_btn is not None and self._nav_inst_btn is not None:
                if key == "installed":
                    self._nav_lib_btn.remove_css_class("active")
                    self._nav_inst_btn.add_css_class("active")
                else:
                    self._nav_inst_btn.remove_css_class("active")
                    self._nav_lib_btn.add_css_class("active")
            self._refresh_library()

        def _on_avatar_clicked(self) -> None:
            if not self._steam_logged_in:
                self._open_steam_login()
                return
            name = self._steam_persona or "Steam Hesabı"
            dlg = Adw.AlertDialog(
                heading=name,
                body=f"Sahip olunan: {len(self._steam_owned)} oyun",
            )
            dlg.add_response("refresh", "Yenile")
            dlg.add_response("login", "Hesap Değiştir")
            dlg.add_response("close", "Kapat")
            dlg.set_default_response("close")
            dlg.connect("response", lambda _d, r: self._handle_account_dialog(r))
            dlg.present(self)

        def _handle_account_dialog(self, response: str) -> None:
            if response == "refresh":
                self._fetch_steam()
            elif response == "login":
                self._open_steam_login()

        def _open_steam_login(self) -> None:
            if self._steam_login_btn is not None:
                self._steam_login_btn.set_sensitive(False)

            def _worker() -> None:
                err: str | None = None
                try:
                    steam_login(self._socket_path)
                except BridgeError as exc:
                    err = user_message(exc)

                def _done() -> bool:
                    if self._steam_login_btn is not None:
                        self._steam_login_btn.set_sensitive(True)
                    if err:
                        self._toast(err)
                    else:
                        self._schedule_steam_poll(fast=True)
                    return False

                GLib.idle_add(_done)

            threading.Thread(target=_worker, daemon=True).start()

        def _schedule_steam_poll(self, fast: bool = False, delay_s: int = 0) -> None:
            if self._poll_scheduled:
                return
            self._poll_scheduled = True
            delay_s = delay_s or (2 if fast else 3)

            def _tick() -> bool:
                self._poll_scheduled = False
                self._fetch_steam()
                return False

            GLib.timeout_add_seconds(delay_s, _tick)

        def _fetch_steam(self) -> None:
            def _worker() -> None:
                try:
                    st = steam_status(self._socket_path)
                except BridgeError:
                    GLib.idle_add(self._on_steam_state, None, [], "", "")
                    return
                logged = bool(st.get("logged_in"))
                persona = str(st.get("persona_name", "") or "")
                avatar = str(st.get("avatar_url", "") or "")
                owned_items: list[dict[str, Any]] = []
                if logged:
                    try:
                        owned_items = list_steam_owned(self._socket_path)
                    except BridgeError:
                        owned_items = []
                GLib.idle_add(self._on_steam_state, logged, owned_items, persona, avatar, int(st.get("owned", 0) or 0))

            threading.Thread(target=_worker, daemon=True).start()

        def _on_steam_state(
            self,
            logged: bool | None,
            owned_items: list[dict[str, Any]],
            persona: str,
            avatar: str,
            reported_owned: int = 0,
        ) -> bool:
            before = (self._steam_logged_in, self._steam_owned, self._steam_avatar_url)
            self._steam_logged_in = logged
            self._steam_persona = persona
            self._steam_avatar_url = avatar
            if logged is True:
                self._steam_owned = steam_records(owned_items, default_installed=False)
                if len(self._steam_owned) != self._last_owned_logged:
                    self._last_owned_logged = len(self._steam_owned)
                    print(f"STEAM_OWNED_LISTED={len(self._steam_owned)}", flush=True)
                self._steam_login_card.set_visible(False)
                if avatar:
                    key = self._covers.avatar_key(avatar)
                    self._covers.fetch_async(
                        key,
                        [avatar],
                        lambda p, k=key: GLib.idle_add(self._apply_avatar, k, p),
                    )
                # reported_owned counts the same partly filled table, so it cannot tell that the sync is done
                same = before[0] is True and len(before[1]) == len(self._steam_owned)
                self._owned_unchanged = self._owned_unchanged + 1 if same else 0
                if not self._steam_owned or reported_owned > len(self._steam_owned):
                    self._schedule_steam_poll(fast=False)
                elif delay := steam_poll_delay(self._owned_unchanged):
                    self._schedule_steam_poll(delay_s=delay)
                if before == (logged, self._steam_owned, avatar) and self._owned_unchanged:
                    return False  # nothing new: do not rebuild the grid under the user's finger
            elif logged is False:
                self._steam_owned = []
                self._steam_login_card.set_visible(True)
                self._avatar_stack.set_visible_child_name("icon")
                self._schedule_steam_poll(fast=True)
            else:
                self._steam_login_card.set_visible(True)
                self._avatar_stack.set_visible_child_name("icon")

            self._refresh_library()
            if self._detail_refresh_cb is not None:
                self._detail_refresh_cb()
            return False

        def _apply_avatar(self, key: str, path: Path | None) -> bool:
            tex = self._texture_for_path(key, path, width=84, height=84)
            if tex is not None:
                self._avatar_pic.set_from_paintable(tex)
                self._avatar_stack.set_visible_child_name("img")
            return False

        def _all_games(self) -> list[GameRecord]:
            self._store.ensure_preseeded_hades()
            local = self._store.load_games()
            return local + self._steam_owned

        def _refresh_library(self) -> None:
            games = filter_and_sort_games(
                self._all_games(),
                query=self._search_query,
                filt=self._filter_mode,
                sort_by=self._sort_mode,
                downloading_appids=set(self._downloads.keys()),
            )
            self._grid_store.remove_all()
            if games:
                self._grid_store.splice(0, 0, [GameItem(g) for g in games])
                self._grid_scroll.set_visible(True)
                self._empty_box.set_visible(False)
            else:
                self._grid_scroll.set_visible(False)
                self._empty_box.set_visible(True)

        def _on_grid_setup(self, _factory: Any, list_item: Any) -> None:
            card = Gtk.Overlay()
            card.set_size_request(104, 170)
            card.set_hexpand(True)
            card.set_margin_start(3)
            card.set_margin_end(3)
            card.set_margin_top(3)
            card.set_margin_bottom(3)
            card.set_overflow(Gtk.Overflow.HIDDEN)
            card.add_css_class("steam-cover-card")

            pic = Gtk.Picture(content_fit=Gtk.ContentFit.COVER, can_shrink=True)
            pic.set_size_request(104, 170)
            pic.set_hexpand(True)
            pic.set_vexpand(True)
            card.set_child(pic)

            fallback = Gtk.Label(wrap=True, justify=Gtk.Justification.CENTER)
            fallback.add_css_class("steam-cover-fallback")
            fallback.set_halign(Gtk.Align.CENTER)
            fallback.set_valign(Gtk.Align.CENTER)
            card.add_overlay(fallback)

            badge = Gtk.Label(label="KURULU")
            badge.add_css_class("steam-installed-badge")
            badge.set_halign(Gtk.Align.END)
            badge.set_valign(Gtk.Align.START)
            badge.set_margin_top(5)
            badge.set_margin_end(5)
            badge.set_visible(False)
            card.add_overlay(badge)

            prog = Gtk.ProgressBar()
            prog.add_css_class("steam-cover-progress")
            prog.set_valign(Gtk.Align.END)
            prog.set_hexpand(True)
            prog.set_visible(False)
            card.add_overlay(prog)

            pin_btn_desktop = Gtk.Button(label="Masaüstüne ekle")
            pin_btn_android = Gtk.Button(label="Android ana ekranına ekle")
            pin_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            pin_box.set_margin_start(6)
            pin_box.set_margin_end(6)
            pin_box.set_margin_top(6)
            pin_box.set_margin_bottom(6)
            pin_box.append(pin_btn_desktop)
            pin_box.append(pin_btn_android)
            pin_pop = Gtk.Popover()
            pin_pop.set_child(pin_box)
            pin_pop.set_parent(card)
            pin_btn_desktop.connect("clicked", lambda _b, c=card: self._pin_from_card(c, "desktop"))
            pin_btn_android.connect("clicked", lambda _b, c=card: self._pin_from_card(c, "android"))
            long_press = Gtk.GestureLongPress()
            long_press.connect("pressed", lambda _g, x, y, c=card: self._show_pin_menu(c, x, y))
            right_click = Gtk.GestureClick()
            right_click.set_button(3)
            right_click.connect("pressed", lambda _g, _n, x, y, c=card: self._show_pin_menu(c, x, y))
            card.add_controller(long_press)
            card.add_controller(right_click)

            card._fallback = fallback
            card._pic = pic
            card._badge = badge
            card._prog = prog
            card._pin_pop = pin_pop
            card._pin_android = pin_btn_android
            card._game = None
            card._bound_id = None
            list_item.set_child(card)

        def _on_grid_bind(self, _factory: Any, list_item: Any) -> None:
            item = list_item.get_item()
            card = list_item.get_child()
            if item is None or card is None:
                return
            game: GameRecord = item.game
            card._bound_id = game.id
            card._game = game
            card._pin_android.set_visible(game.steam_appid > 0)
            card._fallback.set_label(game.name)
            card._fallback.set_visible(True)
            card._pic.set_paintable(None)
            card._badge.set_visible(bool(game.installed))

            dl = self._downloads.get(game.steam_appid) if game.steam_appid > 0 else None
            if dl is not None:
                card._prog.set_fraction(max(0.0, min(1.0, dl)))
                card._prog.set_visible(True)
            else:
                card._prog.set_visible(False)

            if game.steam_appid > 0:
                key = f"capsule_{game.steam_appid}"
                cached = self._covers.cached_path(key)
                target_id = game.id
                if cached is not None:
                    self._texture_async(key, cached, lambda t, c=card, tid=target_id: self._set_card_cover(c, tid, t))
                    return
                urls = capsule_candidate_urls(game)
                self._covers.fetch_async(
                    key,
                    urls,
                    lambda p, k=key, c=card, tid=target_id: GLib.idle_add(self._on_cover_ready, c, tid, k, p),
                )

        def _on_grid_unbind(self, _factory: Any, list_item: Any) -> None:
            card = list_item.get_child()
            if card is not None:
                card._bound_id = None
                card._game = None
                card._pin_pop.popdown()
                card._pic.set_paintable(None)

        def _on_cover_ready(self, card: Any, target_id: str, key: str, path: Path | None) -> bool:
            if getattr(card, "_bound_id", None) != target_id or path is None:
                return False
            self._texture_async(key, path, lambda t: self._set_card_cover(card, target_id, t))
            return False

        def _show_pin_menu(self, card: Any, x: float, y: float) -> None:
            if card._game is None:
                return
            rect = Gdk.Rectangle()
            rect.x, rect.y, rect.width, rect.height = int(x), int(y), 1, 1
            card._pin_pop.set_pointing_to(rect)
            card._pin_pop.popup()

        def _pin_from_card(self, card: Any, target: str) -> None:
            card._pin_pop.popdown()
            if card._game is not None:
                self._pin_game(card._game, target)

        def _game_icon_png(self, game: GameRecord, size: int) -> bytes | None:
            # Reuses the library capsule cache: downloads once, then scales to PNG.
            if game.steam_appid <= 0:
                return None
            key = f"capsule_{game.steam_appid}"
            path = self._covers.cached_path(key)
            if path is None:
                done = threading.Event()
                got: list[Path | None] = []

                def _on_done(p: Path | None) -> None:
                    got.append(p)
                    done.set()

                self._covers.fetch_async(key, capsule_candidate_urls(game), _on_done)
                done.wait(30)
                path = got[0] if got else None
            return scale_to_png(str(path), size) if path else None

        def _pin_game(self, game: GameRecord, target: str) -> None:
            def _worker() -> None:
                try:
                    if target == "desktop":
                        png = self._game_icon_png(game, 256)
                        icon = ""
                        if png:
                            icon_dir = DEFAULT_CACHE_DIR.parent / "icons"
                            icon_dir.mkdir(parents=True, exist_ok=True)
                            icon_path = icon_dir / f"{game.steam_appid}.png"
                            icon_path.write_bytes(png)
                            icon = str(icon_path)
                        write_game_desktop_entry(game, Path.home() / ".local/share/applications", icon=icon)
                        msg = f"{game.name} masaüstüne eklendi"
                    else:
                        png = self._game_icon_png(game, 192)
                        send_pin_request(game.name, "game", steam_appid=game.steam_appid,
                                         icon_png=png, socket_path=self._socket_path)
                        msg = f"{game.name} Android ana ekranına eklendi"
                except Exception as exc:
                    msg = user_message(exc)
                GLib.idle_add(self._toast, msg)

            threading.Thread(target=_worker, daemon=True).start()

        def _on_grid_activate(self, grid: Any, pos: int) -> None:
            item = grid.get_model().get_item(pos)
            if item is not None:
                self._open_game_page(item.game)

        def _pick_exe(self) -> None:
            dialog = Gtk.FileDialog(title="Windows .exe Seç")
            flt = Gtk.FileFilter()
            flt.set_name("Windows oyunları (*.exe)")
            flt.add_pattern("*.exe")
            flt.add_pattern("*.EXE")
            filters = Gio.ListStore.new(Gtk.FileFilter)
            filters.append(flt)
            dialog.set_filters(filters)
            dialog.set_default_filter(flt)
            downloads = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DOWNLOAD)
            if downloads and Path(downloads).is_dir():
                dialog.set_initial_folder(Gio.File.new_for_path(downloads))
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
                self._toast(user_message(exc))
                return
            self._refresh_library()
            self._open_game_page(game)

        def _open_game_page(self, game: GameRecord) -> None:
            prof = self._store.get_profile(game.id)
            state = {"game": game, "size_text": "Hesaplanıyor…" if game.steam_appid else ""}

            header = Adw.HeaderBar()
            header.add_css_class("steam-header")
            info_btn = Gtk.Button(icon_name="dialog-information-symbolic", tooltip_text="Detaylar")
            header.pack_end(info_btn)

            toolbar = Adw.ToolbarView()
            toolbar.add_css_class("steam-page")
            toolbar.add_top_bar(header)

            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
            outer.set_margin_top(12)
            outer.set_margin_bottom(24)
            outer.set_margin_start(14)
            outer.set_margin_end(14)

            hero_overlay = Gtk.Overlay()
            hero_overlay.set_size_request(-1, 185)
            hero_overlay.set_overflow(Gtk.Overflow.HIDDEN)
            hero_overlay.add_css_class("steam-hero-box")

            hero_pic = Gtk.Picture(content_fit=Gtk.ContentFit.COVER, can_shrink=True)
            hero_pic.set_hexpand(True)
            hero_pic.set_vexpand(True)
            hero_overlay.set_child(hero_pic)

            scrim = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            scrim.add_css_class("steam-hero-scrim")
            scrim.set_valign(Gtk.Align.END)
            scrim.set_hexpand(True)
            scrim.set_margin_top(60)

            hero_text_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            hero_text_box.set_margin_start(12)
            hero_text_box.set_margin_end(12)
            hero_text_box.set_margin_bottom(10)
            hero_text_box.set_margin_top(40)
            hero_title = Gtk.Label(label=game.name, xalign=0, wrap=True)
            hero_title.add_css_class("steam-hero-title")
            hero_sub = Gtk.Label(label="Kurulu" if game.installed else "Kurulu değil", xalign=0)
            hero_sub.add_css_class("steam-hero-sub")
            hero_sub.set_ellipsize(3)
            hero_text_box.append(hero_title)
            hero_text_box.append(hero_sub)
            scrim.append(hero_text_box)
            hero_overlay.add_overlay(scrim)
            outer.append(hero_overlay)

            if game.steam_appid > 0:
                key = f"hero_{game.steam_appid}"
                self._covers.fetch_async(
                    key,
                    hero_candidate_urls(game),
                    lambda p, k=key: GLib.idle_add(self._apply_hero, hero_pic, k, p),
                )

            progress_bar = Gtk.ProgressBar(visible=False)
            progress_bar.set_show_text(True)
            outer.append(progress_bar)

            action_btn = Gtk.Button()
            action_btn.set_size_request(-1, 52)
            outer.append(action_btn)

            summary_label = Gtk.Label(label=summarize_profile(prof), wrap=True, xalign=0.5)
            summary_label.add_css_class("dim-label")
            outer.append(summary_label)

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
                lambda _r: self._open_settings_page(state["game"], settings_row, summary_label),
            )
            actions_group.add(settings_row)

            if not game.steam_appid:
                remove_row = Adw.ActionRow(title="Kütüphaneden Kaldır", activatable=True)
                remove_row.add_prefix(Gtk.Image.new_from_icon_name("user-trash-symbolic"))
                remove_row.add_css_class("error")
                remove_row.connect("activated", lambda _r: self._remove_game(state["game"]))
                actions_group.add(remove_row)
            outer.append(actions_group)

            def _sync_detail_ui() -> None:
                cur: GameRecord = state["game"]
                # Match updated record if Steam library refreshed
                if cur.steam_appid > 0:
                    updated = next((g for g in self._steam_owned if g.steam_appid == cur.steam_appid), None)
                    if updated is not None:
                        cur = updated
                        state["game"] = cur
                dl = self._downloads.get(cur.steam_appid) if cur.steam_appid > 0 else None
                action_btn.remove_css_class("steam-play-btn")
                action_btn.remove_css_class("steam-primary-btn")
                if dl is not None:
                    pct = int(round(dl * 100))
                    hero_sub.set_label(f"İndiriliyor %{pct}")
                    progress_bar.set_fraction(max(0.0, min(1.0, dl)))
                    progress_bar.set_text(f"%{pct}")
                    progress_bar.set_visible(True)
                    action_btn.set_label(f"İndiriliyor %{pct}")
                    action_btn.set_sensitive(False)
                    action_btn.add_css_class("steam-primary-btn")
                elif cur.installed:
                    progress_bar.set_visible(False)
                    size_txt = state["size_text"]
                    hero_sub.set_label(f"Kurulu · {size_txt}" if size_txt and size_txt != "Hesaplanıyor…" else "Kurulu")
                    action_btn.set_label("Oyna")
                    action_btn.set_sensitive(True)
                    action_btn.add_css_class("steam-play-btn")
                else:
                    progress_bar.set_visible(False)
                    size_txt = state["size_text"]
                    hero_sub.set_label(f"Kurulu değil · {size_txt}" if size_txt else "Kurulu değil")
                    action_btn.set_label("Kur")
                    action_btn.set_sensitive(True)
                    action_btn.add_css_class("steam-primary-btn")

            def _on_action(_b: Any) -> None:
                cur: GameRecord = state["game"]
                if cur.installed:
                    self._trigger_launch(cur, action_btn)
                elif cur.steam_appid > 0:
                    self._start_steam_install(cur.steam_appid, _sync_detail_ui)

            action_btn.connect("clicked", _on_action)

            def _show_info(_b: Any) -> None:
                cur: GameRecord = state["game"]
                lines = []
                if cur.steam_appid > 0:
                    lines.append(f"Steam AppID: {cur.steam_appid}")
                if state["size_text"]:
                    lines.append(f"Boyut: {state['size_text']}")
                if cur.exe:
                    lines.append(f"Çalıştırılabilir: {cur.exe}")
                dlg = Adw.AlertDialog(heading=cur.name, body="\n".join(lines) or "Detay yok")
                dlg.add_response("ok", "Tamam")
                dlg.present(self)

            info_btn.connect("clicked", _show_info)
            _sync_detail_ui()
            self._detail_refresh_cb = _sync_detail_ui

            if game.steam_appid > 0:
                def _fetch_info() -> None:
                    try:
                        info = steam_app_info(game.steam_appid, self._socket_path)
                    except BridgeError:
                        return

                    def _apply() -> bool:
                        sz = int(info.get("size", 0) or info.get("install_size", 0) or 0)
                        state["size_text"] = format_size(sz)
                        if info.get("installed") and info.get("exe"):
                            state["game"] = GameRecord(
                                id=state["game"].id,
                                name=state["game"].name,
                                exe=str(info["exe"]),
                                steam_appid=state["game"].steam_appid,
                                capsule_url=state["game"].capsule_url,
                                hero_url=state["game"].hero_url,
                                header_url=state["game"].header_url,
                                installed=True,
                                last_played=state["game"].last_played,
                            )
                        _sync_detail_ui()
                        return False

                    GLib.idle_add(_apply)

                threading.Thread(target=_fetch_info, daemon=True).start()

            clamp = Adw.Clamp(maximum_size=600, child=outer)
            scrolled = Gtk.ScrolledWindow(child=clamp)
            toolbar.set_content(scrolled)

            nav_page = Adw.NavigationPage(title=game.name, tag=f"game-{game.id}", child=toolbar)
            nav_page.connect("hidden", lambda _p: self._clear_detail_cb(_sync_detail_ui))
            self._nav.push(nav_page)

        def _clear_detail_cb(self, cb: Callable[[], None]) -> None:
            if self._detail_refresh_cb is cb:
                self._detail_refresh_cb = None

        def _apply_hero(self, pic: Any, key: str, path: Path | None) -> bool:
            tex = self._texture_for_path(key, path, width=640, height=320)
            if tex is not None:
                pic.set_paintable(tex)
            return False

        def _start_steam_install(self, appid: int, on_ui_update: Callable[[], None]) -> None:
            self._downloads[appid] = 0.0
            on_ui_update()
            self._refresh_library()
            busy = {"b": False, "stop": False}

            def _poll_worker() -> None:
                try:
                    r = steam_progress(appid, self._socket_path)
                    err = None
                except BridgeError as exc:
                    r, err = {}, user_message(exc)
                GLib.idle_add(_poll_done, r, err)

            def _poll_done(r: dict[str, Any], err: str | None) -> bool:
                busy["b"] = False
                if err:
                    self._downloads.pop(appid, None)
                    busy["stop"] = True
                    self._toast(err)
                    on_ui_update()
                    self._refresh_library()
                elif r.get("done"):
                    self._downloads.pop(appid, None)
                    busy["stop"] = True
                    self._fetch_steam()
                    on_ui_update()
                else:
                    self._downloads[appid] = float(r.get("progress", 0.0) or 0.0)
                    on_ui_update()
                    self._refresh_library()
                return False

            def _tick() -> bool:
                if busy["stop"]:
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
                    err = user_message(exc)
                GLib.idle_add(_started, err)

            def _started(err: str | None) -> bool:
                if err:
                    self._downloads.pop(appid, None)
                    self._toast(err)
                    on_ui_update()
                    self._refresh_library()
                else:
                    GLib.timeout_add_seconds(2, _tick)
                return False

            threading.Thread(target=_start_worker, daemon=True).start()

        def _trigger_launch(self, game: GameRecord, button: Any) -> None:
            button.set_sensitive(False)
            prof = self._store.get_profile(game.id)

            def _worker() -> None:
                err: str | None = None
                try:
                    launch_game(game, prof, socket_path=self._socket_path)
                except Exception as exc:
                    err = user_message(exc)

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

            grafik = Adw.PreferencesGroup(title="Grafik")
            grafik.add(_combo_row(
                Adw, Gtk, "Çözünürlük", "540p bu oyunda açılmıyor, 1066x600 seç" if game.steam_appid == 214490 else "Oyun penceresi çözünürlüğü",
                [(r, f"{r} (bazı oyunlar açılmaz)" if r == "960x540" else r) for r in RESOLUTIONS], p.resolution,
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
            if os.path.exists("/dev/kgsl-3d0"):  # Adreno: two drivers to choose from
                grafik.add(_combo_row(
                    Adw, Gtk, "GPU Sürücüsü", "Görüntü bozuksa Turnip'i dene",
                    VULKAN_DRIVERS, p.vulkanDriver,
                    lambda v: update("vulkanDriver", v),
                ))
            grafik.add(_combo_row(
                Adw, Gtk, "DXVK Sürümü", "Direct3D 9/10/11 -> Vulkan",
                [(v, {"none": "Yok (Yerleşik)", "auto": "Otomatik"}.get(v, v)) for v in DXVK_VERSIONS], p.dxvkVersion,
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
                [(x, "Otomatik" if x == "AUTO" else x.title()) for x in FEXCORE_PRESETS], p.fexcorePreset,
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

            inp = Adw.PreferencesGroup(title="Kontroller")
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
            header.add_css_class("steam-header")
            toolbar = Adw.ToolbarView(content=prefs)
            toolbar.add_css_class("steam-page")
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

    _start_hang_watchdog()
    app = GameCenterApp()
    return app.run(None)


def run_cli(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="lodos-gamecenter", description="LodOS Game Center")
    parser.add_argument("--config-dir", default=None, help="Override config directory")
    parser.add_argument("--socket", default=DEFAULT_SOCKET_PATH, help="Host launch bridge socket path")
    parser.add_argument("--add-exe", default=None, help="Add executable path to library")
    parser.add_argument("--name", default=None, help="Display name when adding executable")
    parser.add_argument("--list", action="store_true", help="List library games")
    parser.add_argument("--list-steam-owned", action="store_true", help="List all owned Steam games")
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

    if args.list_steam_owned:
        for game in steam_records(list_steam_owned(args.socket), default_installed=False):
            print(f"{game.id}\t{game.name}\t{'installed' if game.installed else 'not_installed'}")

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

    if args.add_exe or args.list or args.list_steam_owned or args.set_game:
        return 0

    return run_gui(store, socket_path=args.socket)


def _start_hang_watchdog(limit_s: float = 2.0) -> None:
    """Log all thread stacks when the GTK main loop stalls (12-20: user saw a 20 s freeze we could not reproduce)."""
    import time
    import traceback

    from gi.repository import GLib

    log = Path.home() / ".cache" / "lodos-gamecenter" / "hang.log"
    main_id = threading.get_ident()
    last = [time.monotonic()]

    def _tick() -> bool:
        last[0] = time.monotonic()
        return True

    def _watch() -> None:
        dumped_for = 0.0
        while True:
            time.sleep(0.5)
            stalled = time.monotonic() - last[0]
            if stalled < limit_s or dumped_for == last[0]:
                continue
            dumped_for = last[0]
            frames = sys._current_frames()
            text = [f"--- {time.strftime('%F %T')} main loop stalled {stalled:.1f}s"]
            for tid, frame in frames.items():
                text.append(f"thread {tid}{' (main)' if tid == main_id else ''}:")
                text.extend(line.rstrip() for line in traceback.format_stack(frame))
            out = "\n".join(text) + "\n"
            print(out, file=sys.stderr, flush=True)
            try:
                log.parent.mkdir(parents=True, exist_ok=True)
                if log.exists() and log.stat().st_size > 256 * 1024:
                    log.unlink()
                with log.open("a", encoding="utf-8") as f:
                    f.write(out)
            except OSError:
                pass

    GLib.timeout_add(250, _tick)
    threading.Thread(target=_watch, name="gc-hang-watchdog", daemon=True).start()


def main(argv: list[str] | None = None) -> int:
    return run_cli(argv)
