// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class FastFstatTest {
    private val paths = GuestPaths(
        nativeLibDir = "/nlib",
        filesDir = Files.createTempDirectory("fast-fstat-files").toFile().absolutePath,
        rootfsDir = Files.createTempDirectory("fast-fstat-rootfs").toFile().absolutePath,
        runDir = "/files/run",
        tmpDir = "/cache/tmp",
    )

    @Test fun enabledDesktopSessionAddsHostEnv() {
        val desktopSession = GuestSpec(paths, cmd = listOf("/bin/bash"), prootFastFstat = true)
        assertEquals("1", GuestLaunch.hostEnv(desktopSession)["PROOT_FAST_FSTAT"])
    }

    @Test fun disabledSettingOmitsHostEnv() {
        val desktopSession = GuestSpec(paths, cmd = listOf("/bin/bash"))
        assertFalse(GuestLaunch.hostEnv(desktopSession).containsKey("PROOT_FAST_FSTAT"))
    }

    @Test fun setupAndAptSpecsOmitHostEnvEvenWhenSettingIsEnabled() {
        // Setup/package commands do not opt into the desktop-session-only GuestSpec flag.
        val setup = GuestSpec(paths, cmd = listOf("apt-get", "install", "example"))
        assertFalse(GuestLaunch.hostEnv(setup).containsKey("PROOT_FAST_FSTAT"))
    }
}
