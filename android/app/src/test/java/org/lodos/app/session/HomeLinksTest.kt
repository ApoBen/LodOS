// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import java.nio.file.Paths
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Expectations changed 2026-12-22: the app has no storage permission any more, so nothing links into /sdcard. */
class HomeLinksTest {
    @get:Rule val tmp = TemporaryFolder()
    private val home by lazy { File(tmp.root, "home").apply { mkdirs() } }

    @Test fun foldersAreInTheHomeAndIsIdempotent() {
        repeat(2) { HomeLinks.apply(home) }
        for (d in listOf("Masaüstü", "İndirilenler", "Resimler", "Müzik", "Videolar", "Belgeler")) assertTrue(d, File(home, d).isDirectory)
        assertTrue(File(home, ".config/user-dirs.dirs").readText().contains("XDG_DOWNLOAD_DIR=\"\$HOME/İndirilenler\"\n"))
        assertFalse(File(home, "Android").exists())
    }

    @Test fun oldFoldersMoveAndPhoneLinksGo() {
        File(home, "Android/Belgeler").mkdirs(); File(home, "Android/Belgeler/notes.txt").writeText("keep")
        Files.createSymbolicLink(File(home, "Android/İndirilenler").toPath(), Paths.get("/sdcard/Download"))
        File(home, ".config/gtk-3.0").mkdirs(); File(home, ".config/gtk-3.0/bookmarks").writeText("file:///x X\nfile:///sdcard Telefon\n")
        HomeLinks.apply(home)
        assertEquals("keep", File(home, "Belgeler/notes.txt").readText())
        assertFalse(Files.isSymbolicLink(File(home, "İndirilenler").toPath()))
        assertEquals("file:///x X\n", File(home, ".config/gtk-3.0/bookmarks").readText())
    }

    @Test fun aNonEmptyNewFolderIsNeverReplaced() {
        File(home, "Android/Belgeler").mkdirs(); File(home, "Android/Belgeler/old.txt").writeText("old")
        File(home, "Belgeler").mkdirs(); File(home, "Belgeler/new.txt").writeText("new")
        HomeLinks.apply(home)
        assertEquals("old", File(home, "Android/Belgeler/old.txt").readText())
        assertEquals("new", File(home, "Belgeler/new.txt").readText())
    }
}
