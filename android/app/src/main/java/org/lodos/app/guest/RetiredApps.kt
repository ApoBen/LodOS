// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File

/**
 * T456: one-time cleanup of desktop apps the user no longer wants, on rootfs trees that were
 * already provisioned (removing them from the install lists alone leaves existing installs untouched).
 *
 * Two stamps so an offline first run still removes the apps and retries only the install later:
 *  - [PURGE_STAMP]: retired packages purged (works offline).
 *  - [INSTALL_STAMP]: replacement apps installed (needs network; retried on the next start until it succeeds).
 */
object RetiredApps {
    /** Web, Calculator, Clocks, the duplicate foot terminal, GNOME Text Editor and GTK demo leftovers. */
    val RETIRED = listOf(
        "epiphany-browser",
        "gnome-calculator",
        "gnome-clocks",
        "foot",
        "gnome-text-editor",
        "gtk-4-examples",
    )

    /**
     * Debian/GNOME stock wallpapers (LodOS ships its own Altair set). Purged only when apt would remove
     * nothing else, because desktop metapackages may depend on them.
     */
    val STOCK_ARTWORK = listOf("desktop-base", "gnome-backgrounds")

    /** Mousepad replaces GNOME Text Editor; micro becomes the default terminal editor (nano stays as fallback). */
    val REPLACEMENTS = listOf("mousepad", "micro")

    const val PURGE_STAMP = "var/lib/lodos/retired-apps.v1"
    const val INSTALL_STAMP = "var/lib/lodos/replacement-apps.v1"
    const val INSTALL_ATTEMPTED_STAMP = "var/lib/lodos/replacement-apps.attempted.v1"

    fun needsRun(rootfs: File): Boolean =
        !File(rootfs, PURGE_STAMP).isFile || !File(rootfs, INSTALL_STAMP).isFile

    /** Fast purge: removes retired packages without network. Works offline. */
    fun purgeScript(): String = """
        export DEBIAN_FRONTEND=noninteractive
        mkdir -p /var/lib/lodos
        if [ ! -f /$PURGE_STAMP ]; then
          present=""
          for p in ${RETIRED.joinToString(" ")}; do
            dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' && present="${'$'}present ${'$'}p"
          done
          for p in ${STOCK_ARTWORK.joinToString(" ")}; do
            dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' || continue
            rem="${'$'}(apt-get -s purge "${'$'}p" 2>/dev/null | awk '/^(Purg|Remv) /{print ${'$'}2}' | tr '\n' ' ')"
            [ "${'$'}rem" = "${'$'}p " ] && present="${'$'}present ${'$'}p"
          done
          if [ -n "${'$'}present" ]; then
            apt-get purge -y -q ${'$'}present && apt-get autoremove --purge -y -q && apt-get clean && touch /$PURGE_STAMP
          else
            touch /$PURGE_STAMP
          fi
        fi
        [ -f /$PURGE_STAMP ]
    """.trimIndent()

    /** Install replacement apps: apt-get update + install (needs network). Runs in background. */
    fun installScript(): String = """
        export DEBIAN_FRONTEND=noninteractive
        mkdir -p /var/lib/lodos
        if [ ! -f /$INSTALL_STAMP ]; then
          if [ ! -f /$INSTALL_ATTEMPTED_STAMP ]; then
            if apt-get update -q && apt-get install -y -q --no-install-recommends ${REPLACEMENTS.joinToString(" ")} \
                 systemd- systemd-sysv- dbus-user-session- libpam-systemd-; then
              update-alternatives --set editor /usr/bin/micro || true
              mkdir -p /etc/xdg
              grep -qs '^text/plain=' /etc/xdg/mimeapps.list || {
                grep -qs '^\[Default Applications\]' /etc/xdg/mimeapps.list || printf '[Default Applications]\n' >> /etc/xdg/mimeapps.list
                sed -i '/^\[Default Applications\]/a text/plain=org.xfce.mousepad.desktop' /etc/xdg/mimeapps.list
              }
              apt-get clean
              touch /$INSTALL_STAMP
              touch /$INSTALL_ATTEMPTED_STAMP
            fi
          fi
        fi
        [ -f /$INSTALL_STAMP ]
    """.trimIndent()
}
