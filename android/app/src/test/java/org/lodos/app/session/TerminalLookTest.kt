// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TerminalLookTest {
    private val rootfs: File = Files.createTempDirectory("terminal").toFile()
    private val rc = File(rootfs, "home/lodos/.bashrc")
    private val guestFiles = File("../../scripts/guest")

    @After fun cleanup() { rootfs.deleteRecursively() }

    private fun install() = TerminalLook.install(rootfs) { File(guestFiles, it).inputStream() }
    private fun console() = File(rootfs, "usr/share/glib-2.0/schemas/org.gnome.Console.gschema.xml").apply { parentFile!!.mkdirs(); writeText("") }
    private fun prompt(ps1: String): String {
        val p = ProcessBuilder("bash", "--norc", "-c", "PS1=\$1; . \$2; printf %s \"\$PS1\"", "x", ps1, File(guestFiles, "lodos-bash-prompt").path)
            .redirectErrorStream(true).start()
        return p.inputStream.readBytes().decodeToString().also { p.waitFor() }
    }

    @Test fun lineIsAddedOnceAndNotAfterTheUserRemovedIt() {
        console()
        rc.parentFile!!.mkdirs(); rc.writeText("# mine\n")
        repeat(2) { install() }
        assertEquals(1, Regex("# lodos-prompt").findAll(rc.readText()).count())
        rc.writeText("# mine\n")
        install()
        assertEquals("# mine\n", rc.readText())
        assertTrue(File(rootfs, "usr/share/fonts/truetype/lodos/AdwaitaMono-Regular.ttf").length() > 1_000_000)
    }

    @Test fun nothingWithoutTheTerminal() {
        install()
        assertFalse(File(rootfs, "usr/share/lodos").exists())
    }

    @Test fun onlyDebiansPromptIsReplaced() {
        val chroot = "\${debian_chroot:+(\$debian_chroot)}"
        val plain = chroot + "\\u@\\h:\\w\\$ "
        val colour = chroot + "\\[\\033[01;32m\\]\\u@lodos\\[\\033[00m\\]:\\[\\033[01;34m\\]\\w\\[\\033[00m\\]\\$ "
        assertTrue("❯" in prompt(plain))
        assertTrue("❯" in prompt("\\[\\e]0;\\u@\\h: \\w\\a\\]$colour"))
        for (own in listOf("> ", "\\w \\$ ", "[\\u@\\h \\W]\\$ ")) assertEquals(own, prompt(own))
    }
}
