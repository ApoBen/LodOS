// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionServicesTest {
    private val dir: File = Files.createTempDirectory("session-services").toFile()
    private val rootfs = File(dir, "rootfs").apply { mkdirs() }
    private val relay = File(dir, "liblodos_audio_relay.so").apply { writeText("relay") }
    private val portal = File(rootfs, "usr/share/dbus-1/services/org.freedesktop.portal.Desktop.service")

    @After fun cleanup() { dir.deleteRecursively() }

    private fun install() = SessionServices.install(rootfs, relay) { "asset:$it".byteInputStream() }

    @Test fun installsExecutableScriptsAndRelayAndCanRunAgain() {
        repeat(2) { install() }
        val script = File(rootfs, "usr/local/bin/lodos-session-services")
        assertEquals("asset:lodos-session-services", script.readText())
        assertTrue(script.canExecute())
        assertEquals("asset:audio-start.sh", File(rootfs, "usr/share/lodos/audio-start.sh").readText())
        assertEquals("asset:pulse-lodos.pa", File(rootfs, "usr/share/lodos/pulse-lodos.pa").readText())
        assertTrue(File(rootfs, "usr/lib/lodos/lodos-audio-relay").canExecute())
    }

    @Test fun disablesPortalActivationAlsoAfterAPackageUpgradeRestoresIt() {
        repeat(2) {
            portal.apply { parentFile.mkdirs(); writeText("v$it") }
            install()
            assertFalse(portal.exists())
            assertEquals("v$it", File(portal.path + ".lodos-disabled").readText())
        }
    }

    @Test fun removesSandboxMarkerFromTheSharedRoot() {
        File(rootfs, ".flatpak-info").writeText("[Instance]")
        install()
        assertFalse(File(rootfs, ".flatpak-info").exists())
    }

    @Test fun packagesAreStampedOnlyAfterSuccessfulInstall() {
        assertTrue(SessionServices.needsPackages(rootfs))
        val s = SessionServices.packagesScript()
        assertTrue(s.indexOf("|| exit 1") in s.indexOf("install -y")..s.indexOf("touch /${SessionServices.PACKAGES_STAMP}"))
        assertTrue(s.contains("systemd- systemd-sysv- dbus-user-session- libpam-systemd-"))
        assertFalse("line continuation must be a single backslash", s.contains("\\\\"))
        File(rootfs, SessionServices.PACKAGES_STAMP).apply { parentFile.mkdirs(); writeText("") }
        assertFalse(SessionServices.needsPackages(rootfs))
    }

    @Test fun phoshSessionStartsServicesAfterTheBusEnvironmentIsSet() {
        val script = GuestSessionService.mobileShellScript("[]")
        val start = script.indexOf(SessionServices.START_LINE)
        assertTrue(start > script.indexOf("dbus-update-activation-environment --all"))
        assertTrue(start < script.indexOf("exec /usr/libexec/phosh"))
    }
}
