// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File

/**
 * Setting "close the desktop while a game runs" (off by default). Android allows 32 child processes for all apps
 * together (see ProcessLimit); a Windows game with the desktop behind it goes above that.
 *
 * No window is ever asked to close and nothing the user opened is ended: the desktop closes only when every running
 * program is one of its own parts. One unknown program (an app, a shell, a command left running) keeps it open.
 */
object DesktopPause {
    /** Parts of a desktop with no app open. They hold nothing the user could lose. */
    private val PARTS = setOf(
        "lodos-init", "liblodos_init.so", "libproot.so", "libtawcroot.so", "proot", "tawcroot",
        "phoc", "phosh", "Xwayland", "dbus-daemon", "squeekboard", "lodos-ime", "liblodos_ime.so",
        "pulseaudio", "gnome-keyring-daemon", "dconf-service", "wl-copy", "busctl", "sleep",
        "xdg-desktop-portal", "xdg-desktop-portal-gtk", "xdg-document-portal", "xdg-permission-store",
    )
    private val INTERPRETERS = setOf("sh", "bash", "dash", "python3", "env")
    /** LodOS's own scripts: Game Center, its launcher, the session services, the device facts for Settings. */
    private val SCRIPTS = setOf("lodos-gamecenter", "lodos-launch-game", "lodos-session-services", "lodos-system-info")
    /** The session's helper is an inline bash script; it reads this pipe. */
    private const val HELPER = "exec 3<>/run/lodos/cmd;"

    internal fun isPart(argv: List<String>): Boolean {
        val program = argv.firstOrNull()?.substringAfterLast('/')?.removePrefix("-") ?: return false
        if (program in PARTS) return true
        if (program in SCRIPTS) return true
        if (program.replace(Regex("[0-9.]+$"), "") !in INTERPRETERS.map { it.trimEnd('3') }) return false
        if (argv.getOrNull(1) == "-c") return argv.getOrNull(2)?.trimStart()?.startsWith(HELPER) == true
        val script = argv.drop(1).firstOrNull { !it.startsWith("-") } ?: return false
        return script.substringAfterLast('/') in SCRIPTS
    }

    /**
     * Names of the running programs that are not part of the desktop; empty = it may close.
     * null = unknown (no compositor found or a program could not be read): it must stay open.
     */
    fun others(packageName: String, procDir: File = File("/proc"), mine: (File) -> Boolean): List<String>? {
        val dirs = procDir.listFiles()?.filter { it.name.toIntOrNull() != null && mine(it) } ?: return null
        var compositor = false
        val found = mutableListOf<String>()
        for (d in dirs) {
            val stat = runCatching { File(d, "stat").readText() }.getOrNull()
            if (stat == null) { if (d.exists()) return null else continue } // ended meanwhile
            if (stat.substringAfterLast(')').trim().firstOrNull() == 'Z') continue
            val argv = runCatching { File(d, "cmdline").readText() }.getOrNull()?.split('\u0000')?.dropLastWhile { it.isEmpty() }
            if (argv.isNullOrEmpty()) { if (d.exists()) return null else continue }
            if (argv[0] == packageName || argv[0].startsWith("$packageName:")) continue
            if (argv[0].substringAfterLast('/') == "phoc") compositor = true
            if (!isPart(argv)) found += argv[0].substringAfterLast('/')
        }
        return found.takeIf { compositor }
    }
}
