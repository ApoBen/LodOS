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
    const val PACKAGES_STAMP = "var/lib/lodos/session-services.v3"

    const val STORE_SCRIPT = "/usr/local/bin/lodos-store-install"
    const val APP_SCRIPT = "/usr/local/bin/lodos-app"
    const val FLATHUB_REPO = "/usr/share/lodos/flathub.flatpakrepo"
    /** Exists while the user wants the app store; the guest script installs it in the background and resumes. */
    const val STORE_WANTED = "var/lib/lodos/store.wanted"
    /** Measured 2026-12-22 on Flathub: Bazaar + its GNOME runtime, one language. */
    const val STORE_DOWNLOAD_MB = 565
    const val STORE_DISK_GB = "1.7"

    /** Session script line: Flathub is a default remote (works offline), then the store when it is wanted. */
    const val STORE_LINE = "if command -v flatpak >/dev/null; then ( (flatpak --user remote-add --if-not-exists flathub $FLATHUB_REPO >/tmp/lodos-flathub-remote.log 2>&1; sleep 8; exec $STORE_SCRIPT >>/tmp/lodos-store-install.log 2>&1) & ) fi"

    fun setStoreWanted(rootfs: File, wanted: Boolean) {
        val f = File(rootfs, STORE_WANTED)
        if (wanted) f.apply { parentFile?.mkdirs() }.writeText("") else f.delete()
    }

    fun storeInstalled(rootfs: File): Boolean =
        java.nio.file.Files.exists(File(rootfs, "home/lodos/.local/share/flatpak/app/io.github.kolunmi.Bazaar/current").toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS)

    /** Percent and state from the guest's store-progress file; null = nothing to show. */
    fun parseStoreProgress(json: String): Pair<String, Int>? {
        val state = Regex("\"state\": *\"([a-z]+)\"").find(json)?.groupValues?.get(1) ?: return null
        val percent = Regex("\"percent\": *(\\d+)").find(json)?.groupValues?.get(1)?.toInt() ?: 0
        return state to percent.coerceIn(0, 100)
    }

    enum class StoreState { MISSING, NEXT_START, RUNNING, OFFLINE, INSTALLED }

    fun storeState(installed: Boolean, wanted: Boolean, progress: Pair<String, Int>?): StoreState = when {
        wanted && progress?.first == "running" -> StoreState.RUNNING
        installed -> StoreState.INSTALLED
        !wanted -> StoreState.MISSING
        progress?.first == "waiting" -> StoreState.OFFLINE
        else -> StoreState.NEXT_START
    }

    /** "Install the store" in the app list, only while there is no store. The guest writes [STORE_OPEN] when it is tapped. */
    const val STORE_ICON = "usr/local/share/applications/org.lodos.StoreInstaller.desktop"
    const val STORE_OPEN = "store-open"

    /** D-Bus names served by the script on demand; idle helpers would use up Android's limit of 32 child processes. */
    private val ACTIVATED = mapOf(
        "org.freedesktop.portal.Desktop" to "portals",
        "org.freedesktop.impl.portal.desktop.gtk" to "backend",
        "org.freedesktop.secrets" to "keyring",
        "org.freedesktop.impl.portal.Secret" to "keyring",
    )
    private const val SERVICES_DIR = "usr/share/dbus-1/services"
    private const val DISABLED = ".lodos-disabled"

    val PACKAGES = listOf("pulseaudio", "pulseaudio-utils", "gnome-keyring", "xdg-desktop-portal", "xdg-desktop-portal-gtk",
        "flatpak", "gir1.2-flatpak-1.0",  // the store installer (lodos-store-install) drives libflatpak
        "fonts-droid-fallback")  // Japanese and Chinese (no Korean): 1.8 MB to download, Noto CJK is 57 MB

    private val ASSETS = mapOf(
        "lodos-session-services" to GUEST_SCRIPT,
        "audio-start.sh" to "/usr/share/lodos/audio-start.sh",
        "pulse-lodos.pa" to "/usr/share/lodos/pulse-lodos.pa",
        "lodos-store-install" to STORE_SCRIPT,
        "lodos-app" to APP_SCRIPT,
        "flathub.flatpakrepo" to FLATHUB_REPO,
        "lodos-store.svg" to "/usr/share/lodos/lodos-store.svg",
    )

    /** Session script line. Delayed so the services do not compete with the shell for the first frame. */
    const val START_LINE = "if [ -x $GUEST_SCRIPT ]; then ( (sleep 3; exec $GUEST_SCRIPT) & ) fi"

    /** Installs the scripts, sets up activation on demand. Idempotent, runs on every session start. */
    fun install(rootfs: File, openAsset: (String) -> InputStream) {
        for ((asset, guest) in ASSETS) openAsset(asset).use { put(rootfs, guest, it) }
        if (storeInstalled(rootfs)) File(rootfs, STORE_ICON).delete()
        else openAsset(File(STORE_ICON).name).use { put(rootfs, "/$STORE_ICON", it) }
        if (File(rootfs, SERVICES_DIR).isDirectory) for ((name, what) in ACTIVATED) {
            val f = File(rootfs, "$SERVICES_DIR/$name.service")
            File(f.path + DISABLED).delete()
            f.writeText("[D-BUS Service]\nName=$name\nExec=/bin/bash $GUEST_SCRIPT $what\n")
        }
        // MTP/camera/iPhone/online-account monitors: six idle processes for devices an Android app cannot reach.
        File(rootfs, "usr/share/gvfs/remote-volume-monitors").listFiles().orEmpty()
            .filter { it.name.endsWith(".monitor") }.forEach { f -> f.renameTo(File(f.path + DISABLED)) }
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
        apt-get clean
        mkdir -p /var/lib/lodos && touch /$PACKAGES_STAMP
    """.trimIndent()

    internal fun put(rootfs: File, guest: String, input: InputStream) {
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
