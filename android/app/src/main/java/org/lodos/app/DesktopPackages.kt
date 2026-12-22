// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.lodos.app.guest.GuestUserSetup
import org.lodos.app.guest.SystemctlShim

// Guest shell scripts that turn the base Debian archive into the desktop. Run by DesktopProvisioner on a first
// install and by ProbeActivity from adb.

/** apt/dpkg settings, Android network groups, DNS, no service starts, the lodos user. Same as scripts/guest-setup.sh. */
internal fun guestSetupScript(): String = """
    set -e
    mkdir -p /etc/apt/apt.conf.d /etc/dpkg/dpkg.cfg.d
    printf '%s\n' 'APT::Sandbox::User "root";' 'Acquire::Retries "3";' 'APT::Install-Recommends "false";' > /etc/apt/apt.conf.d/01lodos
    printf '%s\n' 'force-unsafe-io' > /etc/dpkg/dpkg.cfg.d/01lodos
    for g in aid_inet:3003 aid_net_raw:3004 aid_net_admin:3005 aid_net_bw_stats:3006 aid_net_bw_acct:3007 aid_everybody:9997; do
      n=${'$'}{g%%:*}; id=${'$'}{g##*:}
      grep -q "^${'$'}n:" /etc/group || echo "${'$'}n:x:${'$'}id:root,lodos" >> /etc/group
    done
    if [ -L /etc/resolv.conf ] || ! grep -q '^nameserver' /etc/resolv.conf 2>/dev/null; then
      rm -f /etc/resolv.conf
      printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > /etc/resolv.conf
    fi
    printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
    chmod 755 /usr/sbin/policy-rc.d
    # an install that was stopped or killed halfway leaves dpkg waiting for this
    dpkg --configure -a || true
    echo cfg-ok
""".trimIndent() + "\n" + GuestUserSetup.ENSURE_USER_SHELL_SCRIPT

internal const val FC_CACHE_STAMP = "/var/lib/lodos/fc-cache.stamp"
internal const val DESKTOP_APPS_STAMP = "/var/lib/lodos/desktop-apps.stamp"
internal const val DESKTOP_APPS_STAMP_VERSION = "10"

internal val DESKTOP_APPS_PACKAGES = listOf(
    "nautilus",
    "mousepad",  // T456: replaces gnome-text-editor
    "micro",     // T456: default terminal editor (nano stays as fallback)
    "gnome-console",
    "gnome-control-center",
    "fastfetch",
    "squeekboard",
    "adwaita-icon-theme",
    "hicolor-icon-theme",  // T659: hicolor index.theme + fallback icons (Phosh grid grey icons)
    "librsvg2-common",     // T659: gdk-pixbuf SVG loader for symbolic icons
    "gsettings-desktop-schemas",
    "locales",
    "tzdata",
    "python3-gi",
    "gir1.2-gtk-4.0",
    "gir1.2-adw-1",
    "xwayland",  // X11 apps; the session switches it on when the binary exists
    "x11-utils",  // T454: xwininfo for the app smoke test (X11 apps such as Krita run via XWayland)
)

internal val FONT_CACHE_WARM_SCRIPT = """
    if command -v fc-cache >/dev/null 2>&1; then
      if [ ! -f "$FC_CACHE_STAMP" ] || { [ -d /usr/share/fonts ] && { [ /usr/share/fonts -nt "$FC_CACHE_STAMP" ] || [ -n "${'$'}(find /usr/share/fonts -newer "$FC_CACHE_STAMP" -print -quit 2>/dev/null)" ]; }; }; then
        mkdir -p /var/lib/lodos
        if fc-cache -f; then touch "$FC_CACHE_STAMP"; fi
      fi
    fi
""".trimIndent()

internal val DESKTOP_APPS_SCRIPT = """
    set -e
    export DEBIAN_FRONTEND=noninteractive
    missing=""
    for p in ${DESKTOP_APPS_PACKAGES.joinToString(" ")}; do
      dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' || missing="${'$'}{missing:-} ${'$'}p"
    done
    stamp_ver=""
    if [ -f "$DESKTOP_APPS_STAMP" ]; then
      stamp_ver="${'$'}(cat "$DESKTOP_APPS_STAMP" 2>/dev/null || true)"
    fi
    if [ "${'$'}stamp_ver" != "$DESKTOP_APPS_STAMP_VERSION" ] || [ -n "${'$'}missing" ]; then
      apt-get update -q
      apt-get install -y -q --no-install-recommends \
        ${DESKTOP_APPS_PACKAGES.joinToString(" ")} \
        systemd- systemd-sysv- dbus-user-session- libpam-systemd-
      # Disable unsupported Tracker3 and LocalSearch3 D-Bus activation.
      for f in /usr/share/dbus-1/services/org.freedesktop.Tracker3*.service /usr/share/dbus-1/services/org.freedesktop.LocalSearch3*.service; do
        if [ -f "${'$'}f" ]; then mv "${'$'}f" "${'$'}f.disabled"; fi
      done
      grep -q '^tr_TR.UTF-8' /etc/locale.gen 2>/dev/null || echo 'tr_TR.UTF-8 UTF-8' >> /etc/locale.gen
      locale-gen tr_TR.UTF-8 || true
      glib-compile-schemas /usr/share/glib-2.0/schemas || true
      apt-get clean
      mkdir -p /var/lib/lodos
      printf '%s\n' "$DESKTOP_APPS_STAMP_VERSION" > "$DESKTOP_APPS_STAMP"
    fi
""".trimIndent() + "\n" + FONT_CACHE_WARM_SCRIPT

internal fun desktopPackagesScript(): String = """
    set -e
    mkdir -p /etc/apt/apt.conf.d
    printf '%s\n' 'APT::Sandbox::User "root";' 'APT::Install-Recommends "false";' > /etc/apt/apt.conf.d/01lodos
    export DEBIAN_FRONTEND=noninteractive
    missing=""
    for p in phoc phosh dbus elogind sysvinit-core libpam-elogind dbus-x11 wl-clipboard \
             libglib2.0-bin gnome-settings-daemon-common hicolor-icon-theme shared-mime-info xkb-data \
             ${SystemctlShim.REQUIRED_PACKAGES.joinToString(" ")}; do
      dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' || missing="${'$'}{missing:-} ${'$'}p"
    done
    for p in systemd systemd-sysv dbus-user-session libpam-systemd; do
      dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' && missing="${'$'}{missing:-} swap"
    done
    if [ -n "${'$'}missing" ]; then
      apt-get update -q
      apt-get install -y -q --allow-remove-essential --no-install-recommends \
        phoc phosh dbus elogind sysvinit-core libpam-elogind dbus-x11 wl-clipboard \
        libglib2.0-bin gnome-settings-daemon-common librsvg2-common hicolor-icon-theme shared-mime-info \
        ${SystemctlShim.REQUIRED_PACKAGES.joinToString(" ")} \
        systemd- systemd-sysv- dbus-user-session- libpam-systemd-
      apt-get clean
    fi
    # a prebuilt archive carries no machine id: every install gets its own
    if ! grep -qE '^[0-9a-f]{32}${'$'}' /etc/machine-id 2>/dev/null; then rm -f /etc/machine-id /var/lib/dbus/machine-id; dbus-uuidgen > /etc/machine-id; fi
""".trimIndent() + "\n" + FONT_CACHE_WARM_SCRIPT + "\n" + GuestUserSetup.ENSURE_USER_SHELL_SCRIPT

internal fun gnomeShellPackagesScript(): String = """
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -q
    apt-get install -y -q --no-install-recommends \
      gnome-shell xwayland xwayland-run dbus-system-bus-common gnome-session-bin mutter-common-bin \
      adwaita-icon-theme librsvg2-common hicolor-icon-theme shared-mime-info gsettings-desktop-schemas fonts-cantarell \
      systemd- systemd-sysv- dbus-user-session- libpam-systemd-
    apt-get clean
""".trimIndent() + "\n" + FONT_CACHE_WARM_SCRIPT
