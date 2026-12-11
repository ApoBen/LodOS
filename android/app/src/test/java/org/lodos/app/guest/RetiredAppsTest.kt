// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.DESKTOP_APPS_PACKAGES
import org.lodos.app.desktopPackagesScript

class RetiredAppsTest {
    @Test fun retiredAppsAreNoLongerInstalledByProvisioning() {
        RetiredApps.RETIRED.forEach { pkg ->
            assertFalse("$pkg must not be in DESKTOP_APPS_PACKAGES", pkg in DESKTOP_APPS_PACKAGES)
            assertFalse("$pkg must not be reinstalled by desktopPackagesScript", Regex("\\b${Regex.escape(pkg)}\\b").containsMatchIn(desktopPackagesScript()))
        }
        RetiredApps.REPLACEMENTS.forEach { assertTrue("$it is provisioned", it in DESKTOP_APPS_PACKAGES) }
    }

    @Test fun scriptPurgesOnlyInstalledPackagesThenWritesStamps() {
        val s = RetiredApps.script()
        val purge = s.indexOf("apt-get purge")
        assertTrue(s.indexOf("dpkg -s") in 0 until purge)
        assertTrue("purge stamp written after purge", s.indexOf("touch /${RetiredApps.PURGE_STAMP}") > purge)
        val install = s.indexOf("apt-get install")
        assertTrue("install stamp written after install", s.lastIndexOf("touch /${RetiredApps.INSTALL_STAMP}") > install)
        assertTrue("stock artwork purge is dry-run guarded", s.indexOf("apt-get -s purge") in 0 until purge)
        assertTrue("keeps systemd exclusions", s.contains("systemd- systemd-sysv- dbus-user-session- libpam-systemd-"))
    }

    @Test fun needsRunUntilBothStampsExist() {
        val root = Files.createTempDirectory("rfs").toFile()
        try {
            assertTrue(RetiredApps.needsRun(root))
            File(root, RetiredApps.PURGE_STAMP).apply { parentFile.mkdirs(); writeText("") }
            assertTrue("install still pending", RetiredApps.needsRun(root))
            File(root, RetiredApps.INSTALL_STAMP).writeText("")
            assertFalse(RetiredApps.needsRun(root))
        } finally {
            root.deleteRecursively()
        }
    }
}
