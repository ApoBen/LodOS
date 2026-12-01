// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import java.nio.file.Paths

/** T254: Turkish XDG dirs in the guest $HOME (/root); linked into phone storage when /sdcard is bound. */
object HomeLinks {
    /** guest dir (Turkish name) -> /sdcard subdir. */
    private val SDCARD_DIRS = linkedMapOf(
        "İndirilenler" to "Download", "Resimler" to "Pictures", "Fotoğraflar" to "DCIM",
        "Müzik" to "Music", "Videolar" to "Movies", "Belgeler" to "Documents",
    )
    private const val PLAIN_DIR = "Masaüstü"

    /**
     * Idempotent; runs on every start. [storage] = host path of phone storage when the
     * /sdcard bind is active, null otherwise (dirs stay plain). Returns the count of visible dirs.
     */
    fun apply(home: File, storage: File?): Int {
        File(home, PLAIN_DIR).mkdirs()
        for ((name, sub) in SDCARD_DIRS) {
            val dir = File(home, name)
            if (storage == null) { if (!dir.isDirectory) dir.mkdirs(); continue }
            // shortcut: non-empty real dir is left unlinked (never clobber data), upgrade = migrate on request
            val path = dir.toPath()
            if (Files.isSymbolicLink(path)) Files.delete(path)
            else if (dir.isDirectory && dir.list().isNullOrEmpty()) dir.delete()
            File(storage, sub).mkdirs()
            if (!Files.exists(path, java.nio.file.LinkOption.NOFOLLOW_LINKS)) {
                Files.createSymbolicLink(path, Paths.get("/sdcard/$sub"))
            }
        }
        if (storage != null) writeTelefonBookmark(home)
        writeUserDirs(home)
        return (SDCARD_DIRS.keys + PLAIN_DIR).count { File(home, it).isDirectory }
    }

    private fun writeTelefonBookmark(home: File) {
        val f = File(home, ".config/gtk-3.0/bookmarks")
        val text = f.takeIf { it.isFile }?.readText().orEmpty()
        if (!text.lines().any { it == "file:///sdcard Telefon" }) {
            f.parentFile?.mkdirs()
            f.writeText(text.trimEnd('\n').let { if (it.isEmpty()) it else "$it\n" } + "file:///sdcard Telefon\n")
        }
    }

    private fun writeUserDirs(home: File) {
        File(home, ".config").mkdirs()
        File(home, ".config/user-dirs.dirs").writeText(
            """XDG_DESKTOP_DIR="${'$'}HOME/$PLAIN_DIR"
XDG_DOWNLOAD_DIR="${'$'}HOME/İndirilenler"
XDG_PICTURES_DIR="${'$'}HOME/Resimler"
XDG_MUSIC_DIR="${'$'}HOME/Müzik"
XDG_VIDEOS_DIR="${'$'}HOME/Videolar"
XDG_DOCUMENTS_DIR="${'$'}HOME/Belgeler"
""")
    }
}
