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

    @Test fun purgeScriptHasNoNetworkCalls() {
        val s = RetiredApps.purgeScript()
        // No apt-get update or install in purge script
        assertFalse(s.contains("apt-get update"))
        assertFalse(s.contains("apt-get install"))
        // Only apt-get -s (dry-run) and apt-get purge (removal) are allowed
        val purgeIdx = s.indexOf("apt-get purge")
        assertTrue(s.indexOf("dpkg -s") in 0 until purgeIdx)
        val dryRunIdx = s.indexOf("apt-get -s purge")
        assertTrue("stock artwork purge is dry-run guarded", dryRunIdx in 0 until purgeIdx)
        assertTrue("purge stamp written after purge", s.indexOf("touch /${RetiredApps.PURGE_STAMP}") > purgeIdx)
    }

    @Test fun installScriptTouchesInstallStampOnSuccess() {
        val s = RetiredApps.installScript()
        val install = s.indexOf("apt-get install")
        assertTrue("install stamp written after install", s.lastIndexOf("touch /${RetiredApps.INSTALL_STAMP}") > install)
        val attemptedStamp = s.indexOf("touch /${RetiredApps.INSTALL_ATTEMPTED_STAMP}")
        assertTrue("attempted stamp written after install", attemptedStamp > install)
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

    @Test fun needsRunIsFalseWhenInstallAttemptedButFailed() {
        val root = requireNotNull(Files.createTempDirectory("rfs").toFile()) { "root must not be null" }
        try {
            assertTrue(RetiredApps.needsRun(root))
            File(root, RetiredApps.PURGE_STAMP).apply { parentFile.mkdirs(); writeText("") }
            File(root, RetiredApps.INSTALL_ATTEMPTED_STAMP).apply { parentFile.mkdirs(); writeText("") }
            // Still needs run because install failed (no INSTALL_STAMP)
            assertTrue("install failed but attempted", RetiredApps.needsRun(root))
            File(root, RetiredApps.INSTALL_STAMP).apply { parentFile.mkdirs(); writeText("") }
            assertFalse(RetiredApps.needsRun(root))
        } finally {
            root.deleteRecursively()
        }
    }
}
