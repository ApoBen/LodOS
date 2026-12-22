// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.io.InputStream

/**
 * Guest side of sound, secret storage, desktop portals and autostart (scripts/guest/lodos-session-services).
 * A desktop normally gets these from systemd --user and gnome-session; the LodOS session runs phosh directly.
 */
object SessionServices {
    const val GUEST_SCRIPT = "/usr/local/bin/lodos-session-services"
    const val GUEST_RELAY = "/usr/lib/lodos/lodos-audio-relay"
    const val PACKAGES_STAMP = "var/lib/lodos/session-services.v1"

    /** D-Bus activation of the portal deadlocks with its GTK backend for 25 s; the script starts both in order. */
    private const val PORTAL_SERVICE = "usr/share/dbus-1/services/org.freedesktop.portal.Desktop.service"
    private const val DISABLED = ".lodos-disabled"

    val PACKAGES = listOf("pulseaudio", "pulseaudio-utils", "gnome-keyring", "xdg-desktop-portal", "xdg-desktop-portal-gtk")

    private val ASSETS = mapOf(
        "lodos-session-services" to GUEST_SCRIPT,
        "audio-start.sh" to "/usr/share/lodos/audio-start.sh",
        "pulse-lodos.pa" to "/usr/share/lodos/pulse-lodos.pa",
    )

    /** Session script line. Delayed so the services do not compete with the shell for the first frame. */
    const val START_LINE = "if [ -x $GUEST_SCRIPT ]; then (sleep 3; exec $GUEST_SCRIPT) & fi"

    /** Installs scripts and relay, disables portal activation. Idempotent, runs on every session start. */
    fun install(rootfs: File, relay: File, openAsset: (String) -> InputStream) {
        for ((asset, guest) in ASSETS) openAsset(asset).use { put(rootfs, guest, it) }
        if (relay.isFile) relay.inputStream().use { put(rootfs, GUEST_RELAY, it) }
        val portal = File(rootfs, PORTAL_SERVICE)
        if (portal.isFile) portal.renameTo(File(portal.path + DISABLED))
        // A sandbox marker in the shared root makes the portal take every app for that flatpak and refuse it.
        File(rootfs, ".flatpak-info").delete()
    }

    fun needsPackages(rootfs: File): Boolean = !File(rootfs, PACKAGES_STAMP).isFile

    /** Needs network; the stamp is written only on success, so an offline start retries on the next one. */
    fun packagesScript(): String = """
        if [ -f /$PACKAGES_STAMP ]; then exit 0; fi
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -q && apt-get -o DPkg::Lock::Timeout=600 install -y -q --no-install-recommends ${PACKAGES.joinToString(" ")} \
          systemd- systemd-sysv- dbus-user-session- libpam-systemd- || exit 1
        if [ -f /$PORTAL_SERVICE ]; then mv -f /$PORTAL_SERVICE /$PORTAL_SERVICE$DISABLED; fi
        apt-get clean
        mkdir -p /var/lib/lodos && touch /$PACKAGES_STAMP
    """.trimIndent()

    private fun put(rootfs: File, guest: String, input: InputStream) {
        val dest = File(rootfs, guest.trimStart('/'))
        dest.parentFile?.apply { mkdirs(); setReadable(true, false); setExecutable(true, false) }
        // Replace instead of overwrite: a leftover process may still execute the old file (ETXTBSY).
        val tmp = File(dest.path + ".new")
        tmp.outputStream().use { input.copyTo(it) }
        tmp.setReadable(true, false)
        tmp.setExecutable(true, false)
        check(tmp.renameTo(dest)) { "cannot install $guest" }
    }
}
