// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import java.io.ByteArrayInputStream
import java.io.File
import java.security.MessageDigest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.lodos.app.device.BundledDriverInstaller
import org.lodos.app.device.GuestGpuEnv

class PanvkDriverFilesTest {
    @get:Rule val tmp = TemporaryFolder()

    private val icdAsset = "panfrost_icd.aarch64.json"
    private val icdJson = """{"file_format_version":"1.0.0","ICD":{"library_path":"/usr/lib/x/libvulkan_panfrost.so","api_version":"1.4.0"}}"""

    private fun elf(size: Int, tag: Byte): ByteArray {
        val b = ByteArray(size)
        b[0] = 0x7f; b[1] = 'E'.code.toByte(); b[2] = 'L'.code.toByte(); b[3] = 'F'.code.toByte()
        b[4] = 2; b[5] = 1; b[6] = 1
        b[16] = 3
        b[18] = (183 and 0xff).toByte(); b[19] = (183 shr 8).toByte()
        if (size > 64) b[64] = tag
        return b
    }

    private fun sha12(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }.take(12)

    private fun bundle(lib: ByteArray): Map<String, ByteArray> = mapOf(
        GuestGpuEnv.PANVK_LIB to lib,
        icdAsset to icdJson.toByteArray(Charsets.UTF_8),
    )

    @Test fun resetToBundledDeletesUserDirReinstallsBundledAndTouchesNothingElse() {
        val filesDir = tmp.newFolder("files")
        val siblingInGpu = File(filesDir, "gpu/keep.txt").apply { parentFile?.mkdirs(); writeText("keep-gpu") }
        val siblingOther = File(filesDir, "rootfs/keep.txt").apply { parentFile?.mkdirs(); writeText("keep-rootfs") }

        val panvk = PanvkDriverFiles(filesDir)
        val userLib = elf(128, 0x11)
        panvk.writeAtomic(panvk.libFile) { it.write(userLib) }
        panvk.writeAtomic(panvk.icdFile) { it.write(icdJson.toByteArray(Charsets.UTF_8)) }
        panvk.markSource(BundledDriverInstaller.SOURCE_USER)
        val stray = File(panvk.dir, "stale-user-note.txt").apply { writeText("old") }
        assertEquals("user", panvk.driverSource())

        val bundledLib = elf(256, 0x22)
        val assets = bundle(bundledLib)
        val outcome = panvk.resetToBundled(assets.keys.toList()) { name -> ByteArrayInputStream(assets.getValue(name)) }

        assertTrue("expected Installed, got $outcome", outcome is BundledDriverInstaller.Outcome.Installed)
        assertFalse((outcome as BundledDriverInstaller.Outcome.Installed).replaced)
        assertArrayEquals(bundledLib, panvk.libFile.readBytes())
        assertTrue(panvk.icdFile.readText().contains("/opt/lodos-gpu/panvk/libvulkan_panfrost.so"))
        assertFalse(stray.exists())
        assertEquals("bundled", panvk.driverSource())
        assertEquals(
            "GPU_DRIVER source=bundled sha256=${sha12(bundledLib)} path=${panvk.dir.path}",
            BundledDriverInstaller.describe(panvk.dir),
        )
        assertEquals("keep-gpu", siblingInGpu.readText())
        assertEquals("keep-rootfs", siblingOther.readText())
    }

    @Test fun resetToBundledReplacesUnmarkedLegacyUserDir() {
        val filesDir = tmp.newFolder("files-legacy")
        val panvk = PanvkDriverFiles(filesDir)
        panvk.dir.mkdirs()
        val legacyLib = elf(128, 0x33)
        panvk.libFile.writeBytes(legacyLib)
        panvk.icdFile.writeText(icdJson)
        assertEquals(
            "GPU_DRIVER source=user sha256=${sha12(legacyLib)} path=${panvk.dir.path}",
            BundledDriverInstaller.describe(panvk.dir),
        )

        val bundledLib = elf(200, 0x44)
        val assets = bundle(bundledLib)
        val outcome = panvk.resetToBundled(assets.keys.toList()) { name -> ByteArrayInputStream(assets.getValue(name)) }

        assertTrue(outcome is BundledDriverInstaller.Outcome.Installed)
        assertArrayEquals(bundledLib, panvk.libFile.readBytes())
        assertEquals(
            "GPU_DRIVER source=bundled sha256=${sha12(bundledLib)} path=${panvk.dir.path}",
            BundledDriverInstaller.describe(panvk.dir),
        )
    }

    @Test fun resetToBundledWithoutBundleDeletesUserDirAndReportsNone() {
        val filesDir = tmp.newFolder("files-nobundle")
        val sibling = File(filesDir, "gpu/keep.txt").apply { parentFile?.mkdirs(); writeText("keep") }
        val panvk = PanvkDriverFiles(filesDir)
        panvk.writeAtomic(panvk.libFile) { it.write(elf(128, 0x55)) }
        panvk.writeAtomic(panvk.icdFile) { it.write(icdJson.toByteArray(Charsets.UTF_8)) }
        panvk.markSource(BundledDriverInstaller.SOURCE_USER)

        val outcome = panvk.resetToBundled(emptyList()) { error("unexpected open $it") }

        assertEquals(BundledDriverInstaller.Outcome.NoBundle, outcome)
        assertFalse(panvk.dir.exists())
        assertFalse(panvk.isInstalled())
        assertEquals("none", panvk.driverSource())
        assertEquals(
            "GPU_DRIVER source=none sha256=? path=${panvk.dir.path}",
            BundledDriverInstaller.describe(panvk.dir),
        )
        assertEquals("keep", sibling.readText())
    }
}
