// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.terminal

import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Test
import org.lodos.app.guest.GuestPaths
import org.lodos.app.lite.LiteMode
import org.lodos.app.lite.Tier

class TerminalLaunchSpecTest {
    private fun paths() = Files.createTempDirectory("terminal").toFile().let { root ->
        FileTree(root).paths
    }
    private class FileTree(private val root: java.io.File) {
        private val fs = java.io.File(root, "rootfs").apply { mkdirs() }
        val paths = GuestPaths("/nlib", root.absolutePath, fs.absolutePath, java.io.File(root,"run").apply{mkdirs()}.absolutePath,
            java.io.File(root,"tmp").apply{mkdirs()}.absolutePath)
    }

    @Test fun shellIsLoginBash() {
        val spec = TerminalLaunchSpec(true, null, "Europe/Istanbul")
        val argv = spec.argv(paths())
        assertTrue(argv.takeLast(3).containsAll(listOf("/bin/bash", "-l")))
        assertEquals("/root", spec.env(paths())["HOME"])
    }
    @Test fun uses256ColorTerminal() { assertEquals("xterm-256color", TerminalLaunchSpec(true, null, "UTC").env(paths())["TERM"]) }
    @Test fun passesAndroidTimezone() { assertEquals("Europe/Istanbul", TerminalLaunchSpec(true, null, "Europe/Istanbul").env(paths())["TZ"]) }
    @Test fun liteProfileIsIncluded() {
        val env = TerminalLaunchSpec(true, LiteMode.profileFor(Tier.LOW), "UTC").env(paths())
        assertEquals("1", env["LODOS_LITE"]); assertEquals("0", env["GTK_ENABLE_ANIMATIONS"])
    }
    @Test fun fullProfileIsIncluded() { assertEquals("0", TerminalLaunchSpec(true, LiteMode.profileFor(Tier.HIGH), "UTC").env(paths())["LODOS_LITE"]) }
    @Test fun missingRootfsFailsBeforeBuild() {
        try { TerminalLaunchSpec(false, null, "UTC").guestSpec(paths()); fail("expected missing rootfs") }
        catch (_: IllegalArgumentException) { }
    }
    @Test fun rejectsInvalidTimezone() {
        try { TerminalLaunchSpec(true, null, "UTC\nBAD=1").guestSpec(paths()); fail("expected invalid timezone") }
        catch (_: IllegalArgumentException) { }
    }
}
