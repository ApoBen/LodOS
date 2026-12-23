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
    private val portal = File(rootfs, "usr/share/dbus-1/services/org.freedesktop.portal.Desktop.service")

    @After fun cleanup() { dir.deleteRecursively() }

    private fun install() = SessionServices.install(rootfs) { "asset:$it".byteInputStream() }

    @Test fun storeIconOnlyWhileThereIsNoStore() {
        val icon = File(rootfs, SessionServices.STORE_ICON)
        install()
        assertTrue(icon.isFile)
        val app = File(rootfs, "home/lodos/.local/share/flatpak/app/io.github.kolunmi.Bazaar").apply { mkdirs() }
        Files.createSymbolicLink(File(app, "current").toPath(), File("aarch64/stable").toPath())
        install()
        assertFalse(icon.exists())
    }

    @Test fun storeStates() {
        fun state(installed: Boolean, wanted: Boolean, p: Pair<String, Int>?) = SessionServices.storeState(installed, wanted, p).name
        assertEquals("MISSING", state(false, false, null))
        assertEquals("MISSING", state(false, false, "off" to 30))
        assertEquals("NEXT_START", state(false, true, null))
        assertEquals("RUNNING", state(false, true, "running" to 3))
        assertEquals("OFFLINE", state(false, true, "waiting" to 3))
        assertEquals("RUNNING", state(true, true, "running" to 99))
        assertEquals("INSTALLED", state(true, false, null))
    }

    @Test fun installsExecutableScriptsAndCanRunAgain() {
        repeat(2) { install() }
        val script = File(rootfs, "usr/local/bin/lodos-session-services")
        assertEquals("asset:lodos-session-services", script.readText())
        assertTrue(script.canExecute())
        assertEquals("asset:audio-start.sh", File(rootfs, "usr/share/lodos/audio-start.sh").readText())
        assertEquals("asset:pulse-lodos.pa", File(rootfs, "usr/share/lodos/pulse-lodos.pa").readText())
    }

    /** Expectation changed 2026-12-22: portals and secrets start on demand (Android's limit), no longer with the session. */
    @Test fun portalsAndSecretsStartOnDemandAlsoAfterAPackageUpgrade() {
        val root = java.nio.file.Files.createTempDirectory("svc").toFile()
        try {
            val dir = File(root, "usr/share/dbus-1/services").apply { mkdirs() }
            val portal = File(dir, "org.freedesktop.portal.Desktop.service")
            repeat(2) {
                portal.writeText("[D-BUS Service]\nExec=/usr/libexec/xdg-desktop-portal\n") // the package's own file
                SessionServices.install(root) { "x".byteInputStream() }
                assertTrue(portal.readText().endsWith("Exec=/bin/bash ${SessionServices.GUEST_SCRIPT} portals\n"))
                assertTrue(File(dir, "org.freedesktop.secrets.service").readText().endsWith(" keyring\n"))
            }
        } finally { root.deleteRecursively() }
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

    @Test fun storeProgressFileIsParsed() {
        assertEquals("running" to 42, SessionServices.parseStoreProgress("""{"state": "running", "percent": 42, "error": ""}"""))
        assertEquals("waiting" to 7, SessionServices.parseStoreProgress("""{"state": "waiting", "percent": 7, "error": "a \\"percent\\": 99"}"""))
        assertEquals(null, SessionServices.parseStoreProgress(""))
    }

    @Test fun storeIsWantedOnlyWhileTheMarkerExists() {
        val rootfs = Files.createTempDirectory("store").toFile().apply { deleteOnExit() }
        SessionServices.setStoreWanted(rootfs, true)
        assertTrue(File(rootfs, SessionServices.STORE_WANTED).isFile)
        SessionServices.setStoreWanted(rootfs, false)
        assertFalse(File(rootfs, SessionServices.STORE_WANTED).exists())
        assertFalse(SessionServices.storeInstalled(rootfs))
    }
}
