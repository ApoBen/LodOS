// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.junit.Assert.assertTrue
import org.junit.Test

class DesktopAppsScriptTest {
    @Test fun disablesTrackerAndLocalSearchActivationAfterInstall() {
        val script = DESKTOP_APPS_SCRIPT
        val install = script.indexOf("apt-get install -y -q --no-install-recommends")
        val tracker = script.indexOf("Tracker3")
        val localSearch = script.indexOf("LocalSearch3")
        val clean = script.indexOf("apt-get clean")

        assertTrue("desktop package install is present", install >= 0)
        assertTrue("Tracker3 service handling follows package install", tracker > install)
        assertTrue("LocalSearch3 service handling follows package install", localSearch > install)
        assertTrue("service handling precedes apt cleanup", clean > tracker && clean > localSearch)
        assertTrue("service files are disabled idempotently", script.contains("if [ -f \"${'$'}f\" ]; then mv \"${'$'}f\" \"${'$'}f.disabled\"; fi"))
    }

    @Test fun desktopProvisioningScriptsWarmFontCacheWithStampGuard() {
        listOf(
            "desktop-packages" to desktopPackagesScript(),
            "desktop-apps" to DESKTOP_APPS_SCRIPT,
            "gnome-shell-pkgs" to gnomeShellPackagesScript(),
        ).forEach { (name, script) ->
            val install = script.indexOf("apt-get install")
            val stamp = script.indexOf("/var/lib/lodos/fc-cache.stamp")
            val fontsGuard = script.indexOf("/usr/share/fonts -nt")
            val fcCache = script.indexOf("fc-cache -f")
            val touchStamp = script.indexOf("touch \"/var/lib/lodos/fc-cache.stamp\"")

            assertTrue("$name: apt-get install is present", install >= 0)
            assertTrue("$name: fc-cache.stamp guard follows package install", stamp > install)
            assertTrue("$name: /usr/share/fonts freshness guard is present", fontsGuard > install)
            assertTrue("$name: fc-cache -f follows stamp guard", fcCache > stamp)
            assertTrue("$name: stamp is updated only after fc-cache -f", touchStamp > fcCache)
        }
    }

    @Test fun desktopPackagesScriptCreatesLodosUserIdempotently() {
        val script = desktopPackagesScript()
        assertTrue(script.contains("getent group 1000"))
        assertTrue(script.contains("groupadd -g 1000 lodos"))
        assertTrue(script.contains("getent passwd 1000"))
        assertTrue(script.contains("useradd -M -u 1000 -g 1000 -d /home/lodos -s /bin/bash"))
        assertTrue(script.contains("mkdir -p /home/lodos"))
    }
}
