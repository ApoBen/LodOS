// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.ByteArrayInputStream
import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.SystemdUserShim

class SystemdUserShimSessionTest {
    private val root = Files.createTempDirectory("shim-session").toFile()
    private val files = File(root, "files").apply { mkdirs() }
    private val rootfs = File(files, "rootfs").apply { mkdirs() }

    private fun steps() = DesktopLaunchPlan.create(
        filesDir = files.absolutePath,
        nativeLibDir = "/native",
        lite = null,
        fgPreset = "off",
    ).steps

    @Test fun shimIsInstalledBeforeTheGuestSessionStarts() {
        val steps = steps()
        val install = steps.indexOfFirst { it is DesktopLaunchPlan.Step.InstallSystemdShim }
        val start = steps.indexOfFirst { it is DesktopLaunchPlan.Step.StartGuest }
        assertEquals(0, install)
        assertTrue(start > install)
        assertEquals(rootfs, (steps[install] as DesktopLaunchPlan.Step.InstallSystemdShim).rootfs)
    }

    @Test fun guestSessionUsesPrivateSessionBus() {
        val spec = (steps().last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertEquals("unix:path=/run/lodos/session_bus", env["DBUS_SESSION_BUS_ADDRESS"])
        assertFalse(env.getValue("DBUS_SESSION_BUS_ADDRESS").contains("/run/user/"))
    }

    @Test fun installedShimIsActivatedOnThatBus() {
        assertTrue(SystemdUserShim.install(rootfs) { ByteArrayInputStream(byteArrayOf(0x7f, 'E'.code.toByte())) })
        val service = File(rootfs, SystemdUserShim.SERVICE).readText()
        assertTrue(service.contains("Name=org.freedesktop.systemd1"))
        assertTrue(service.contains("Exec=/${SystemdUserShim.TARGET}"))
        assertTrue(File(rootfs, SystemdUserShim.TARGET).canExecute())
    }
}
