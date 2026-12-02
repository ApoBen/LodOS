// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.settings.LodosSettings

class FastFstatTest {
    private val paths = GuestPaths(
        nativeLibDir = "/nlib",
        filesDir = Files.createTempDirectory("fast-fstat-files").toFile().absolutePath,
        rootfsDir = Files.createTempDirectory("fast-fstat-rootfs").toFile().absolutePath,
        runDir = "/files/run",
        tmpDir = "/cache/tmp",
    )

    @Test fun settingsDefaultEnablesFastFstatAndCanBeDisabled() {
        assertTrue(LodosSettings().prootFastFstat)
        assertFalse(LodosSettings().copy(prootFastFstat = false).prootFastFstat)
    }

    @Test fun enabledDesktopSessionAddsHostEnv() {
        val desktopSession = GuestSpec(paths, cmd = listOf("/bin/bash"), prootFastFstat = true)
        assertEquals("1", GuestLaunch.hostEnv(desktopSession)["PROOT_FAST_FSTAT"])
    }

    @Test fun disabledSettingOmitsHostEnv() {
        val desktopSession = GuestSpec(paths, cmd = listOf("/bin/bash"))
        assertFalse(GuestLaunch.hostEnv(desktopSession).containsKey("PROOT_FAST_FSTAT"))
    }

    @Test fun appSpecDefaultsToUid1000AndFastFstatOn() {
        val app = GuestLaunch.appSpec(paths, cmd = listOf("/usr/bin/nautilus"))
        val argv = GuestLaunch.buildArgv(app)
        val env = GuestLaunch.buildEnv(app)
        val idIndex = argv.indexOf("-i")
        assertTrue("app cmd must use -i", idIndex >= 0)
        assertEquals("1000:1000", argv[idIndex + 1])
        assertFalse("app cmd must not use -0", "-0" in argv)
        assertEquals("/home/lodos", argv[argv.indexOf("-w") + 1])
        assertEquals("/home/lodos", env["HOME"])
        assertEquals("lodos", env["USER"])
        assertEquals("lodos", env["LOGNAME"])
        assertEquals("1", GuestLaunch.hostEnv(app)["PROOT_FAST_FSTAT"])
        assertEquals("1", env["PROOT_FAST_FSTAT"])
    }

    @Test fun setupAndAptSpecsUseRootAndOmitFastFstatEvenWhenEnabled() {
        val setup = GuestLaunch.setupSpec(paths, cmd = listOf("/bin/sh", "-c", "apt-get update -q && apt-get install -y phosh"))
        assertTrue("-0" in GuestLaunch.buildArgv(setup))
        assertFalse("1000:1000" in GuestLaunch.buildArgv(setup))
        assertFalse(GuestLaunch.hostEnv(setup).containsKey("PROOT_FAST_FSTAT"))
        assertFalse(GuestLaunch.buildEnv(setup).containsKey("PROOT_FAST_FSTAT"))

        // Even if a caller accidentally sets prootFastFstat=true and uid 1000 on apt/dpkg, GuestLaunch forces root + fstat off.
        listOf(
            listOf("apt-get", "install", "example"),
            listOf("/usr/bin/dpkg", "-i", "example.deb"),
            listOf("/bin/sh", "-c", "export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -y foo"),
        ).forEach { cmd ->
            val forced = GuestSpec(
                paths = paths,
                cmd = cmd,
                extraEnv = mapOf("PROOT_FAST_FSTAT" to "1"),
                prootFastFstat = true,
                identity = GuestIdentity.LODOS,
            )
            val argv = GuestLaunch.buildArgv(forced)
            assertTrue("apt/dpkg must use -0 for $cmd", "-0" in argv)
            assertFalse("apt/dpkg must not use 1000:1000 for $cmd", "1000:1000" in argv)
            assertFalse("apt/dpkg hostEnv must omit PROOT_FAST_FSTAT for $cmd", GuestLaunch.hostEnv(forced).containsKey("PROOT_FAST_FSTAT"))
            assertFalse("apt/dpkg buildEnv must omit PROOT_FAST_FSTAT for $cmd", GuestLaunch.buildEnv(forced).containsKey("PROOT_FAST_FSTAT"))
        }
    }
}
