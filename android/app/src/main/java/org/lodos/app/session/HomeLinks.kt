// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files

/** T254/T500: Turkish XDG folders in the Linux home. Android's Files app shows them (HomeDocumentsProvider). */
object HomeLinks {
    const val DOWNLOADS = "İndirilenler"
    private val DIRS = linkedMapOf(
        "DESKTOP" to "Masaüstü", "DOWNLOAD" to DOWNLOADS, "PICTURES" to "Resimler", "MUSIC" to "Müzik",
        "VIDEOS" to "Videolar", "DOCUMENTS" to "Belgeler",
    )

    /** Idempotent; runs on every start. */
    fun apply(home: File) {
        migrate(home)
        DIRS.values.forEach { File(home, it).mkdirs() }
        File(home, ".config").mkdirs()
        File(home, ".config/user-dirs.dirs").writeText(DIRS.entries.joinToString("") { (k, v) -> "XDG_${k}_DIR=\"${'$'}HOME/$v\"\n" })
    }

    /** Until 2026-12-22 the folders were in ~/Android, as links into the phone storage when that permission was given. */
    private fun migrate(home: File) {
        val old = File(home, "Android")
        for (name in DIRS.values) {
            val from = File(old, name)
            if (Files.isSymbolicLink(from.toPath())) { Files.delete(from.toPath()); continue }
            val to = File(home, name)
            if (from.isDirectory && to.list().isNullOrEmpty()) { to.delete(); from.renameTo(to) }
        }
        if (old.list()?.isEmpty() == true) old.delete()
        val bookmarks = File(home, ".config/gtk-3.0/bookmarks")
        val lines = bookmarks.takeIf { it.isFile }?.readLines() ?: return
        if (PHONE in lines) bookmarks.writeText((lines - PHONE).joinToString("") { "$it\n" })
    }

    private const val PHONE = "file:///sdcard Telefon"
}
