// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.lodos.app.settings.LodosSettings

class DesktopPauseTest {
    @get:Rule val tmp = TemporaryFolder()
    private var pid = 100

    private fun proc(vararg argv: String, state: Char = 'S') = File(tmp.root, "${pid++}").apply {
        mkdirs()
        File(this, "cmdline").writeText(argv.joinToString("") { it + "\u0000" })
        File(this, "stat").writeText("$name (x) $state 1 1")
    }

    private fun bareDesktop() {
        proc("org.lodos.app")
        proc("org.lodos.app:steam")
        proc("/data/app/x/lib/arm64/libtawcroot.so", "-r", "/rootfs", "/sbin/lodos-init")
        proc("/sbin/lodos-init")
        proc("dbus-daemon", "--config-file=/x")
        proc("/usr/bin/phoc", "-C", "/tmp/lodos-desk-phoc.ini")
        proc("/usr/libexec/phosh", "--unlocked")
        proc("bash", "-c", "exec 3<>/run/lodos/cmd; last=x; while :; do :; done")
        proc("squeekboard")
        proc("pulseaudio", "-n")
        proc("/usr/bin/python3", "/usr/local/bin/lodos-gamecenter")
    }

    private fun others() = DesktopPause.others("org.lodos.app", tmp.root) { true }

    @Test fun offUnlessChosen() = assertFalse(LodosSettings().closeDesktopInGame)

    @Test fun bareDesktopWithGameCenterMayClose() {
        bareDesktop()
        proc("python3", "/usr/local/bin/lodos-launch-game", "x")
        proc("/usr/bin/python3", "/usr/local/bin/lodos-system-info")
        proc("gnome-text-editor", state = 'Z') // already ended
        assertEquals(emptyList<String>(), others())
    }

    @Test fun anyOtherProgramKeepsItOpen() {
        bareDesktop()
        for (argv in listOf(
            listOf("/usr/bin/gnome-text-editor", "--gapplication-service"), listOf("kgx"), listOf("-bash"), listOf("bash"),
            listOf("bash", "-c", "make"), listOf("python3", "work.py"), listOf("python3", "-c", "x", "lodos-gamecenter"),
            listOf("python3"), listOf("/usr/bin/krita"), listOf("apt", "install", "x"), listOf("sh", "/tmp/phoc"),
            listOf("C:\\windows\\explorer.exe"), listOf("/usr/bin/flatpak", "run", "x"),
        )) {
            val d = proc(*argv.toTypedArray())
            assertEquals("$argv", 1, others()?.size)
            d.deleteRecursively()
        }
        assertEquals(emptyList<String>(), others())
    }

    @Test fun unknownStateKeepsItOpen() {
        assertEquals(null, others()) // nothing readable
        proc("squeekboard")
        assertEquals("no compositor", null, others())
        bareDesktop()
        val hidden = proc()
        assertEquals("a program without a name", null, others())
        hidden.deleteRecursively()
        File(tmp.root, "999").mkdirs()
        assertEquals("a program that cannot be read", null, others())
    }

    @Test fun otherUsersDoNotCount() {
        bareDesktop()
        val foreign = proc("/system/bin/logd")
        assertEquals(emptyList<String>(), DesktopPause.others("org.lodos.app", tmp.root) { it != foreign })
        assertTrue(others()!!.contains("logd"))
    }
}
