// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DesktopProvisionerTest {
    @get:Rule val tmp = TemporaryFolder()

    private fun nativeLibs() = tmp.newFolder("lib").also { dir ->
        for (n in listOf("liblodos_init.so", "liblodos_systemctl.so", "liblodos_elogind_shim.so")) File(dir, n).writeText(n)
    }

    /** What the package steps would leave behind. */
    private fun fakePackages(rootfs: File) {
        for (f in listOf("usr/bin/phoc", "usr/libexec/phosh", "usr/bin/dbus-daemon")) {
            File(rootfs, f).apply { parentFile!!.mkdirs(); writeText("x") }
        }
        File(rootfs, "usr/share/dbus-1/system.conf").apply {
            parentFile!!.mkdirs(); writeText("<busconfig>\n  <user>messagebus</user>\n</busconfig>\n")
        }
    }

    @Test fun baseArchiveGetsADesktopOnceAndIsThenLeftAlone() {
        val rootfs = tmp.newFolder("rootfs")
        assertTrue(DesktopProvisioner.needsRun(rootfs))
        val ran = mutableListOf<String>()
        val progress = mutableListOf<Int>()
        val error = DesktopProvisioner.run(rootfs, nativeLibs(), { step, line ->
            ran += step.name
            if (step.name == "desktop") { fakePackages(rootfs); line("pmstatus:phosh:50.0:Unpacking phosh") }
            0
        }, { percent, _ -> progress += percent })
        assertNull(error)
        assertEquals(listOf("setup", "desktop", "apps", "services", "defaults"), ran)
        assertEquals(progress.sorted(), progress)
        assertEquals(100, DesktopProvisioner.steps().sumOf { it.weight })
        assertFalse(DesktopProvisioner.needsRun(rootfs))
        assertFalse("messagebus" in File(rootfs, "usr/share/dbus-1/system.conf").readText())
        assertTrue(Files.isSymbolicLink(File(rootfs, "etc/systemd/system/lodos-phosh.target.wants/lodos-phoc.service").toPath()))
        File(rootfs, "sbin/lodos-init").delete()
        assertTrue("an interrupted install is repaired", DesktopProvisioner.needsRun(rootfs))
    }

    @Test fun appUpdateReplacesInitOnce() {
        val rootfs = tmp.newFolder("rootfs")
        val libs = nativeLibs()
        assertTrue(DesktopProvisioner.refreshRuntime(rootfs, libs, "apk1"))
        File(libs, "liblodos_init.so").writeText("new init")
        assertFalse(DesktopProvisioner.refreshRuntime(rootfs, libs, "apk1"))
        assertTrue(DesktopProvisioner.refreshRuntime(rootfs, libs, "apk2"))
        assertEquals("new init", File(rootfs, "sbin/lodos-init").readText())
        assertTrue(File(rootfs, "sbin/lodos-init").canExecute())
    }

    @Test fun failedDesktopStepReportsAptErrorAndStops() {
        val ran = mutableListOf<String>()
        val error = DesktopProvisioner.run(tmp.newFolder("rootfs"), nativeLibs(), { step, line ->
            ran += step.name
            if (step.name == "desktop") { line("E: Unable to fetch some archives"); 100 } else 0
        }, { _, _ -> })
        assertEquals("desktop: E: Unable to fetch some archives", error)
        assertEquals(listOf("setup", "desktop"), ran)
    }

    @Test fun optionalStepFailureKeepsTheDesktop() {
        val rootfs = tmp.newFolder("rootfs")
        assertNull(DesktopProvisioner.run(rootfs, nativeLibs(), { step, _ ->
            if (step.name == "desktop") fakePackages(rootfs)
            if (step.optional) 100 else 0
        }, { _, _ -> }))
    }

    /** Not a check: scripts/pc-clean-install-test.sh uses it to run the app's own install code on a real rootfs. */
    @Test fun exportForCleanInstallTest() {
        val out = System.getenv("LODOS_PROVISION_OUT")
        assumeTrue(out != null)
        DesktopProvisioner.steps().forEachIndexed { i, step ->
            File(out!!, "$i-${step.name}${if (step.optional) ".optional" else ""}.sh").writeText(step.script + "\n")
        }
        val rootfs = System.getenv("LODOS_PROVISION_ROOTFS") ?: return
        DesktopProvisioner.installRuntime(File(rootfs), File(System.getenv("LODOS_PROVISION_LIBS")!!))
        assertFalse(DesktopProvisioner.needsRun(File(rootfs)))
        writeSession(File(rootfs))
    }

    /** What GuestSessionService.configureUnlockedPhosh adds at every start, as far as it does not need Android. */
    private fun writeSession(rootfs: File) {
        val repo = generateSequence(File("").absoluteFile) { it.parentFile }.first { File(it, "scripts/guest").isDirectory }
        SessionServices.install(rootfs, File(repo, "build/audio-relay/x86_64/lodos-audio-relay")) { File(repo, "scripts/guest/$it").inputStream() }
        for ((theme, target) in listOf("dark" to Wallpapers.DEFAULT, "light" to Wallpapers.DEFAULT_LIGHT)) {
            File(repo, "android/app/src/main/assets/wallpapers/${Wallpapers.assetName("portrait", theme)}").copyTo(File(rootfs, target), overwrite = true)
        }
        File(rootfs, "tmp/lodos-phosh-start.sh").apply {
            writeText(GuestSessionService.mobileShellScript("['org.gnome.Nautilus.desktop', 'org.gnome.Console.desktop', 'org.gnome.Settings.desktop']"))
            setExecutable(true, false)
        }
        val units = File(rootfs, "etc/systemd/system")
        File(units, "lodos-phosh.service").apply { writeText(GuestSessionService.sessionPhoshUnit(readText(), "UTC", "C.UTF-8")) }
        File(units, "lodos-phoc.service").apply { writeText(GuestSessionService.patchCompositorUnits(readText(), null, false).first) }
    }
}
