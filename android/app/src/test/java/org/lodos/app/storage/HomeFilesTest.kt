// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.storage

import java.io.File
import java.io.FileNotFoundException
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeFilesTest {
    private val dir = Files.createTempDirectory("home-files").toFile()
    private val home = File(dir, "home").apply { mkdirs() }
    private val files = HomeFiles(home)

    @After fun clean() { dir.deleteRecursively() }

    @Test fun nothingOutsideTheHomeIsReachable() {
        File(dir, "secret").writeText("x")
        Files.createSymbolicLink(File(home, "link").toPath(), File(dir, "secret").toPath())
        Files.createSymbolicLink(File(home, "up").toPath(), dir.toPath())
        File(home, ".keys").mkdirs()
        for (id in listOf("../secret", "/etc/passwd", "a/../../secret", "link", "up/secret", ".keys", "a//b", ".")) {
            assertThrows(id, FileNotFoundException::class.java) { files.content(id) }
        }
        assertEquals(emptyList<File>(), files.children(""))
    }

    @Test fun createRenameDelete() {
        val d = files.create("", "Belgeler", true)
        assertEquals("Belgeler/a.txt", files.id(files.create(files.id(d), "a.txt", false)))
        assertEquals("a (1).txt", files.create("Belgeler", "a.txt", false).name)
        assertEquals("b.txt", files.rename("Belgeler/a.txt", "b.txt").name)
        files.delete("Belgeler")
        assertFalse(d.exists())
        assertThrows(FileNotFoundException::class.java) { files.delete("") }
    }

    @Test fun deletingAFolderKeepsWhatItsLinksPointTo() {
        val keep = File(dir, "keep").apply { mkdirs(); File(this, "f").writeText("x") }
        val d = files.create("", "d", true)
        Files.createSymbolicLink(File(d, "l").toPath(), keep.toPath())
        files.delete("d")
        assertTrue(File(keep, "f").isFile)
    }

    @Test fun namesFromOtherAppsAreMadeSafe() {
        assertEquals("_.._etc_passwd", HomeFiles.safeName("/../etc/passwd"))
        assertEquals("bashrc", HomeFiles.safeName(".bashrc"))
        assertEquals("file", HomeFiles.safeName(" .. "))
    }
}
