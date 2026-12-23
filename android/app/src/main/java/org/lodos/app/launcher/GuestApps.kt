// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.io.File

/** The programs of the desktop's app list, read from their desktop entries. */
object GuestApps {
    data class App(val id: String, val name: String)

    /** Earlier folders win, as in the desktop itself. */
    private val DIRS = listOf("home/lodos/.local/share/applications", "home/lodos/.local/share/flatpak/exports/share/applications",
        "usr/local/share/applications", "usr/share/applications")

    fun list(rootfs: File, lang: String): List<App> {
        val seen = HashSet<String>()
        return DIRS.flatMap { File(rootfs, it).listFiles().orEmpty().sorted() }
            .filter { LinuxAppShortcuts.DESKTOP_ID_RE.matches(it.name) && seen.add(it.name) }
            .mapNotNull { f -> name(f, rootfs, lang)?.let { App(f.name, it) } }
            .filter { File(STORE_INSTALLER).name != it.id }
            .sortedBy { it.name.lowercase() }
    }

    /** Flatpak's exports are links that are absolute inside the guest, so Android has to follow them by hand. */
    private fun resolve(f: File, rootfs: File): File {
        var cur = f
        repeat(8) {
            val path = cur.toPath()
            if (!java.nio.file.Files.isSymbolicLink(path)) return cur
            val target = java.nio.file.Files.readSymbolicLink(path).toString()
            cur = if (target.startsWith("/") && !target.startsWith(rootfs.path)) File(rootfs, target) else cur.toPath().resolveSibling(target).toFile()
        }
        return cur
    }

    private fun name(entry: File, rootfs: File, lang: String): String? {
        val lines = runCatching { resolve(entry, rootfs).readLines() }.getOrNull() ?: return null
        val keys = lines.dropWhile { it.trim() != "[Desktop Entry]" }.drop(1).takeWhile { !it.startsWith("[") }
            .mapNotNull { l -> l.split("=", limit = 2).takeIf { it.size == 2 }?.let { it[0].trim() to it[1].trim() } }.toMap()
        if (keys["Type"] != "Application" || keys["NoDisplay"] == "true" || keys["Hidden"] == "true") return null
        // entries for other desktops (Xfce's settings) are not in our app list either
        if (keys["OnlyShowIn"]?.split(";")?.none { it == "GNOME" || it == "Phosh" } == true) return null
        return (keys["Name[$lang]"] ?: keys["Name"])?.takeIf { it.isNotBlank() }
    }

    private const val STORE_INSTALLER = org.lodos.app.session.SessionServices.STORE_ICON
}
