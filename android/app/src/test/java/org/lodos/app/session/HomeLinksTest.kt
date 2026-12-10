// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class HomeLinksTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun withoutStorageDirsArePlainAndNotLinked() {
        val home = File(tmp.root, "root")
        assertEquals(6, HomeLinks.apply(home, null))
        assertTrue(File(home, "Android/İndirilenler").isDirectory)
        assertTrue(!Files.isSymbolicLink(File(home, "Android/İndirilenler").toPath()))
    }

    @Test fun withStorageLinksIntoSdcardAndIsIdempotent() {
        val home = File(tmp.root, "root")
        val storage = File(tmp.root, "storage")
        HomeLinks.apply(home, storage)
        HomeLinks.apply(home, storage)
        assertEquals("/sdcard/Download", Files.readSymbolicLink(File(home, "Android/İndirilenler").toPath()).toString())
        assertTrue(!File(home, "İndirilenler").exists())
        assertEquals("/sdcard/Pictures", Files.readSymbolicLink(File(home, "Android/Resimler").toPath()).toString())
        assertTrue(File(storage, "Download").isDirectory)
        val bookmarks = File(home, ".config/gtk-3.0/bookmarks").readText()
        assertEquals(1, bookmarks.lines().count { it == "file:///sdcard Telefon" })
        assertTrue(File(home, "Android/Müzik").let { Files.isSymbolicLink(it.toPath()) })
    }

    @Test fun nonEmptyRealDirIsNeverClobbered() {
        val home = File(tmp.root, "root")
        val user = File(home, "Android/Belgeler").apply { mkdirs() }
        File(user, "notes.txt").writeText("keep")
        HomeLinks.apply(home, File(tmp.root, "storage"))
        assertTrue(Files.isDirectory(user.toPath()) && !Files.isSymbolicLink(user.toPath()))
        assertEquals("keep", File(user, "notes.txt").readText())
    }
}
