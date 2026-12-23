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
import org.lodos.app.device.DeviceNames
import org.lodos.app.device.SocNames

class SystemIdentityTest {
    private val rootfs: File = Files.createTempDirectory("identity").toFile()
    private val tablet = SystemIdentity.Device("Samsung", "Galaxy Tab S9 Ultra", "Snapdragon 8 Gen 2", true)
    private val debian = "PRETTY_NAME=\"Debian GNU/Linux 13 (trixie)\"\nNAME=\"Debian GNU/Linux\"\nVERSION_ID=\"13\"\nID=debian\n"

    @After fun cleanup() { rootfs.deleteRecursively() }

    private fun file(path: String, text: String) = File(rootfs, path).apply { parentFile!!.mkdirs(); writeText(text) }
    private fun install() = SystemIdentity.install(rootfs, tablet, true, "processor\t: 0\nCPU part\t: 0xd46\n") { "asset:$it".byteInputStream() }

    @Test fun onlyTheDisplayNameChanges() {
        val tr = SystemIdentity.osRelease(debian, true)
        assertTrue(tr.startsWith("PRETTY_NAME=\"LodOS (Debian 13 tabanlı)\"\n"))
        assertEquals(1, Regex("PRETTY_NAME=").findAll(tr).count())
        assertTrue("\nID=debian\n" in tr && "NAME=\"Debian GNU/Linux\"" in tr)
        assertTrue("LodOS (based on Debian 13)" in SystemIdentity.osRelease(debian, false))
    }

    @Test fun aNameChosenInSettingsStays() {
        val first = SystemIdentity.machineInfo("", tablet, true)
        assertTrue("PRETTY_HOSTNAME=\"LodOS Tablet\"" in first && "CHASSIS=\"tablet\"" in first)
        val renamed = first.replace("PRETTY_HOSTNAME=\"LodOS Tablet\"", "PRETTY_HOSTNAME=\"Masa\"")
        val again = SystemIdentity.machineInfo(renamed, tablet, true)
        assertTrue("PRETTY_HOSTNAME=\"Masa\"" in again)
        assertEquals(4, again.trim().lines().size)
        assertFalse('$' in SystemIdentity.machineInfo("", tablet.copy(model = "a\$(id)`x`\""), true))
        assertTrue("LodOS Phone" in SystemIdentity.machineInfo("", tablet.copy(tablet = false), false))
    }

    @Test fun everyCoreGetsAProcessorName() {
        val out = SystemIdentity.cpuinfo("processor\t: 0\nCPU part\t: 0xd46\n\nprocessor\t: 1\nCPU part\t: 0xd4d\n", "X")
        assertEquals(2, Regex("(?m)^model name\t: X$").findAll(out).count())
        assertEquals(out, SystemIdentity.cpuinfo(out, "Y"))
    }

    @Test fun installsTwiceAndReplacesDebiansLinks() {
        file("usr/lib/os-release", debian)
        file("usr/bin/fastfetch", "elf")
        file("usr/share/dbus-1/services/x.service", "")
        val ours = file("home/lodos/.config/fastfetch/config.jsonc", "/usr/local/share/lodos/fastfetch-logo.txt")
        val own = file("root/.config/fastfetch/config.jsonc", "{}")
        file("etc/x", "")
        Files.createSymbolicLink(File(rootfs, "etc/os-release").toPath(), File("../usr/lib/os-release").toPath())
        File(rootfs, "etc/alternatives").mkdirs()
        val emblem = File(rootfs, "etc/alternatives/emblem-vendor-scalable").toPath()
        Files.createSymbolicLink(emblem, File("/usr/share/icons/desktop-base/scalable/emblems/emblem-debian.svg").toPath())
        repeat(2) { install() }
        assertEquals(debian, File(rootfs, "usr/lib/os-release").readText())
        assertTrue("LodOS (Debian 13 tabanlı)" in File(rootfs, "etc/os-release").readText())
        assertEquals("/usr/share/lodos/lodos-logo.svg", Files.readSymbolicLink(emblem).toString())
        assertTrue(File(rootfs, "usr/local/bin/fastfetch").canExecute())
        assertTrue("model name\t: Snapdragon 8 Gen 2" in File(rootfs, SystemIdentity.CPUINFO).readText())
        assertTrue(File(rootfs, "usr/share/dbus-1/services/org.freedesktop.UDisks2.service").isFile)
        assertFalse(ours.exists())
        assertTrue(own.exists())
    }

    @Test fun chipAndDeviceNames() {
        assertEquals("Snapdragon 8 Gen 2", SocNames.displayName("QTI", "SM8550", "qcom"))
        assertEquals("Dimensity 8400", SocNames.displayName("Mediatek", "MT6899Z/A", "mt6899"))
        assertEquals("Google Tensor G9", SocNames.displayName("Google", "Tensor G9", "x"))
        assertEquals("qcom", SocNames.displayName("unknown", "unknown", "qcom"))
        assertEquals("POCO X7 Pro", DeviceNames.salesName("POCO X7 Pro", "Ev telefonu", "2412"))
        assertEquals("SM-X910", DeviceNames.salesName("", "Ev tableti", "SM-X910"))
    }
}
