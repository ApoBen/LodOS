// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.ByteArrayInputStream
import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SystemdUserShimTest {
    private val payload = byteArrayOf(0x7f, 'E'.code.toByte(), 'L'.code.toByte(), 'F'.code.toByte(), 1, 2, 3)

    @Test fun installPlacesExecutableBinaryAndSessionService() {
        val rootfs = Files.createTempDirectory("rootfs").toFile()
        assertTrue(SystemdUserShim.install(rootfs) { ByteArrayInputStream(payload) })
        val target = File(rootfs, SystemdUserShim.TARGET)
        assertTrue(target.isFile)
        assertTrue(target.canExecute())
        assertEquals(payload.toList(), target.readBytes().toList())
        val service = File(rootfs, SystemdUserShim.SERVICE).readText()
        assertTrue(service.contains("Name=org.freedesktop.systemd1"))
        assertTrue(service.contains("Exec=/usr/local/bin/systemd-user-shim"))
    }

    @Test fun missingAssetIsNoOp() {
        val rootfs = Files.createTempDirectory("rootfs").toFile()
        assertFalse(SystemdUserShim.install(rootfs) { null })
        assertFalse(File(rootfs, SystemdUserShim.TARGET).exists())
        assertFalse(File(rootfs, SystemdUserShim.SERVICE).exists())
    }

    @Test fun reinstallWithSameBinarySkipsRewrite() {
        val rootfs = Files.createTempDirectory("rootfs").toFile()
        SystemdUserShim.install(rootfs) { ByteArrayInputStream(payload) }
        assertFalse(SystemdUserShim.install(rootfs) { ByteArrayInputStream(payload) })
        assertEquals(payload.toList(), File(rootfs, SystemdUserShim.TARGET).readBytes().toList())
    }

    @Test fun changedBinaryIsReplaced() {
        val rootfs = Files.createTempDirectory("rootfs").toFile()
        SystemdUserShim.install(rootfs) { ByteArrayInputStream(payload) }
        val newer = payload + byteArrayOf(9)
        assertTrue(SystemdUserShim.install(rootfs) { ByteArrayInputStream(newer) })
        assertEquals(newer.toList(), File(rootfs, SystemdUserShim.TARGET).readBytes().toList())
    }
}
