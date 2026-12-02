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

    @Test fun desktopAppsScriptInstallsSettingsWithoutSystemdAndGuardsWithVersionedStamp() {
        val script = DESKTOP_APPS_SCRIPT
        val install = script.indexOf("apt-get install -y -q --no-install-recommends")
        val clean = script.indexOf("apt-get clean")
        val stampWrite = script.indexOf("printf '%s\\n' \"$DESKTOP_APPS_STAMP_VERSION\" > \"$DESKTOP_APPS_STAMP\"")

        assertTrue("DESKTOP_APPS_PACKAGES includes gnome-control-center", "gnome-control-center" in DESKTOP_APPS_PACKAGES)
        assertTrue("apt-get install is present", install >= 0)
        assertTrue("apt-get install block includes gnome-control-center", script.indexOf("gnome-control-center", install) in install until clean)
        assertTrue("apt-get install keeps systemd exclusions", script.contains("systemd- systemd-sysv- dbus-user-session- libpam-systemd-"))
        assertTrue("no double-backslash line continuation bug", !script.contains("\\\\"))
        assertTrue("checks dpkg status for missing packages including gnome-control-center", script.indexOf("dpkg -s") in 0 until install)
        assertTrue("checks versioned desktop-apps stamp before apt-get", script.indexOf(DESKTOP_APPS_STAMP) in 0 until install)
        assertTrue("writes versioned stamp only after apt-get clean", stampWrite > clean)
    }
}
