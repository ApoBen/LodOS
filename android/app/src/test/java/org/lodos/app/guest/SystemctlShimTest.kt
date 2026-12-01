// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.ByteArrayInputStream
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SystemctlShimTest {
    private val payload = "#!/usr/bin/env python3\n# systemctl3 stub\n".toByteArray()

    @Test fun installPlacesExecutableShimAtGuestSystemctlPath() {
        val rootfs = Files.createTempDirectory("rootfs").toFile()
        SystemctlShim.install(rootfs) { ByteArrayInputStream(payload) }
        val target = java.io.File(rootfs, "usr/local/bin/systemctl")
        assertTrue(target.isFile)
        assertTrue(target.canExecute())
        assertEquals(payload.toList(), target.readBytes().toList())
    }

    @Test fun requiredPackagesIncludePython3ForShim() {
        assertTrue(SystemctlShim.REQUIRED_PACKAGES.contains("python3-minimal"))
        assertTrue(SystemctlShim.REQUIRED_PACKAGES.contains("libpython3-stdlib"))
    }

    @Test fun reinstallIsIdempotent() {
        val rootfs = Files.createTempDirectory("rootfs").toFile()
        SystemctlShim.install(rootfs) { ByteArrayInputStream(payload) }
        SystemctlShim.install(rootfs) { ByteArrayInputStream(payload) }
        assertEquals(payload.toList(), java.io.File(rootfs, SystemctlShim.TARGET).readBytes().toList())
    }
}
