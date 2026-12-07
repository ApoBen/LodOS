// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GuestUserSetupTest {
    @Test fun ensureLodosUserIsIdempotentAndCopiesSkelOnce() {
        val rootfs = Files.createTempDirectory("guest-user-setup").toFile()
        File(rootfs, "etc/skel").apply { mkdirs() }
        File(rootfs, "etc/skel/.bashrc").writeText("# default bashrc\n")
        File(rootfs, "etc/passwd").writeText("root:x:0:0:root:/root:/bin/bash\n")
        File(rootfs, "etc/group").writeText("root:x:0:\n")
        File(rootfs, "etc/shadow").writeText("root:*:19000:0:99999:7:::\n")

        GuestUserSetup.ensureLodosUser(rootfs)
        val bashrc = File(rootfs, "home/lodos/.bashrc")
        assertTrue(File(rootfs, "home/lodos").isDirectory)
        assertEquals("# default bashrc\n", bashrc.readText())
        bashrc.writeText("# user customized\n")

        // Second run must not duplicate entries or overwrite user dotfiles.
        GuestUserSetup.ensureLodosUser(rootfs)
        val passwdLines = File(rootfs, "etc/passwd").readLines()
        val groupLines = File(rootfs, "etc/group").readLines()
        val shadowLines = File(rootfs, "etc/shadow").readLines()
        assertEquals(1, passwdLines.count { it.startsWith("lodos:x:1000:1000:") && it.contains(":/home/lodos:") })
        assertEquals(1, groupLines.count { it == "lodos:x:1000:" })
        assertEquals(1, shadowLines.count { it.startsWith("lodos:") })
        assertEquals("# user customized\n", bashrc.readText())
    }

    @Test fun patchPhocUnitDropsElogindGatingButKeepsSessionBusAndDisplayWaits() {
        val legacy = """
            [Unit]
            Description=Phoc nested on the Android display
            After=elogind.service lodos-sessbus.service
            Requires=elogind.service lodos-sessbus.service
            [Service]
            Type=simple
            ExecStartPre=/usr/local/lib/lodos/wait-for bus system org.freedesktop.login1
            ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/lodos/session_bus
            ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/lodos-host/wayland-0
            ExecStart=/usr/bin/phoc -C /tmp/lodos-desk-phoc.ini
        """.trimIndent() + "\n"

        val patched = GuestUserSetup.patchPhocUnitForNonRoot(legacy)
        assertFalse(patched.contains("elogind.service"))
        assertFalse(patched.contains("org.freedesktop.login1"))
        assertTrue(patched.contains("After=lodos-sessbus.service"))
        assertTrue(patched.contains("Requires=lodos-sessbus.service"))
        assertTrue(patched.contains("ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/lodos/session_bus"))
        assertTrue(patched.contains("ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/lodos-host/wayland-0"))
        assertEquals(patched, GuestUserSetup.patchPhocUnitForNonRoot(patched))
    }

    @Test fun ensureHostnameWritesLodosUpdatesHostsAndAddsBashFallbackIdempotently() {
        val rootfs = Files.createTempDirectory("guest-hostname").toFile()
        File(rootfs, "etc").mkdirs()
        File(rootfs, "home/lodos").mkdirs()
        File(rootfs, "root").mkdirs()
        File(rootfs, "etc/hostname").writeText("LXC_NAME\n")
        File(rootfs, "etc/hosts").writeText("127.0.1.1\tLXC_NAME\n127.0.0.1\tlocalhost\n")
        File(rootfs, "etc/bash.bashrc").writeText("PS1='\\u@\\h:\\w\\$ '\n")
        File(rootfs, "home/lodos/.bashrc").writeText("PS1='\\u@\\h:\\w\\$ '\n")
        File(rootfs, "root/.bashrc").writeText("# root\n")

        GuestUserSetup.ensureHostname(rootfs)
        assertEquals("lodos\n", File(rootfs, "etc/hostname").readText())
        assertTrue(File(rootfs, "etc/hosts").readText().contains("127.0.1.1\tlodos"))
        assertFalse(File(rootfs, "etc/hosts").readText().contains("LXC_NAME"))
        assertTrue(File(rootfs, "etc/bash.bashrc").readText().contains("lodos-hostname"))
        assertTrue(File(rootfs, "home/lodos/.bashrc").readText().contains("lodos-hostname"))
        assertTrue(File(rootfs, "root/.bashrc").readText().contains("lodos-hostname"))

        val before = File(rootfs, "home/lodos/.bashrc").readText()
        GuestUserSetup.ensureHostname(rootfs)
        assertEquals(before, File(rootfs, "home/lodos/.bashrc").readText())
    }
}
