// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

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

class BundledDriverInstallerTest {
    @get:Rule val tmp = TemporaryFolder()

    private val icdAsset = "panfrost_icd.aarch64.json"
    private val icdJson = """{"file_format_version":"1.0.0","ICD":{"library_path":"/usr/lib/x/libvulkan_panfrost.so","api_version":"1.3.0"}}"""

    /** Minimal valid AArch64 ELF64 shared-object header, padded to [size] bytes. */
    private fun elf(size: Int = 128, machine: Int = 183): ByteArray {
        val b = ByteArray(size)
        b[0] = 0x7f; b[1] = 'E'.code.toByte(); b[2] = 'L'.code.toByte(); b[3] = 'F'.code.toByte()
        b[4] = 2; b[5] = 1; b[6] = 1
        b[16] = 3
        b[18] = (machine and 0xff).toByte(); b[19] = (machine shr 8).toByte()
        return b
    }

    private fun installer(
        assets: Map<String, ByteArray>,
        target: File,
    ) = BundledDriverInstaller(
        assetNames = assets.keys.toList(),
        openAsset = { name -> ByteArrayInputStream(assets.getValue(name)) },
        targetDir = target,
    )

    private fun bundle(lib: ByteArray = elf(), icd: String = icdJson) = mapOf(
        GuestGpuEnv.PANVK_LIB to lib,
        icdAsset to icd.toByteArray(Charsets.UTF_8),
    )

    private fun target() = File(tmp.root, "gpu/panvk")

    @Test fun noAssetsIsNoOpAndCreatesNothing() {
        val t = target()
        val out = installer(emptyMap(), t).install()
        assertEquals(BundledDriverInstaller.Outcome.NoBundle, out)
        assertFalse(t.exists())
    }

    @Test fun freshInstallWritesDriverAndBundledMarker() {
        val t = target()
        val lib = elf(200)
        val out = installer(bundle(lib = lib), t).install()
        assertEquals(BundledDriverInstaller.Outcome.Installed((lib.size + icdJsonRewrittenSize()).toLong(), replaced = false), out)
        assertArrayEquals(lib, File(t, GuestGpuEnv.PANVK_LIB).readBytes())
        val icd = File(t, GuestGpuEnv.PANVK_ICD_JSON).readText()
        assertTrue(icd.contains("/opt/lodos-gpu/panvk/libvulkan_panfrost.so"))
        assertTrue(File(t, BundledDriverInstaller.MARKER).readText().contains("source=bundled"))
        assertFalse(File(t, GuestGpuEnv.PANVK_LIB + ".tmp").exists())
    }

    @Test fun userImportedDriverIsLeftUntouched() {
        val t = target()
        t.mkdirs()
        File(t, GuestGpuEnv.PANVK_LIB).writeBytes(elf(64))
        File(t, GuestGpuEnv.PANVK_ICD_JSON).writeText("user icd")
        File(t, BundledDriverInstaller.MARKER).writeText("source=user\n")
        val out = installer(bundle(lib = elf(300)), t).install()
        assertEquals(BundledDriverInstaller.Outcome.UserDriver, out)
        assertArrayEquals(elf(64), File(t, GuestGpuEnv.PANVK_LIB).readBytes())
        assertEquals("user icd", File(t, GuestGpuEnv.PANVK_ICD_JSON).readText())
    }

    @Test fun legacyDriverWithoutMarkerIsReplacedByBundledManifest() {
        val t = target()
        t.mkdirs()
        File(t, GuestGpuEnv.PANVK_LIB).writeBytes(elf(64))
        val lib = elf(200)
        val out = installer(withManifest(lib), t).install()
        assertTrue(out is BundledDriverInstaller.Outcome.Installed)
        assertArrayEquals(lib, File(t, GuestGpuEnv.PANVK_LIB).readBytes())
        assertTrue(File(t, BundledDriverInstaller.MARKER).readText().contains("source=bundled"))
    }

    @Test fun changedBundleSizeReinstallsOverBundledCopy() {
        val t = target()
        installer(bundle(lib = elf(200)), t).install()
        val newLib = elf(500)
        val out = installer(bundle(lib = newLib), t).install()
        assertTrue(out is BundledDriverInstaller.Outcome.Installed)
        assertEquals(true, (out as BundledDriverInstaller.Outcome.Installed).replaced)
        assertArrayEquals(newLib, File(t, GuestGpuEnv.PANVK_LIB).readBytes())
    }

    @Test fun sameSizesAreUnchanged() {
        val t = target()
        installer(bundle(lib = elf(200)), t).install()
        assertEquals(BundledDriverInstaller.Outcome.Unchanged, installer(bundle(lib = elf(200)), t).install())
    }

    @Test fun invalidElfIsRejectedAndTargetUnchanged() {
        val t = target()
        installer(bundle(lib = elf(200)), t).install()
        val before = File(t, GuestGpuEnv.PANVK_LIB).readBytes()
        val out = installer(bundle(lib = elf(300, machine = 62)), t).install()
        assertTrue(out is BundledDriverInstaller.Outcome.Rejected)
        assertTrue((out as BundledDriverInstaller.Outcome.Rejected).reason.contains("architecture"))
        assertArrayEquals(before, File(t, GuestGpuEnv.PANVK_LIB).readBytes())
        assertFalse(File(t, GuestGpuEnv.PANVK_LIB + ".tmp").exists())
    }

    @Test fun invalidIcdRejectedAndNothingWritten() {
        val t = target()
        val out = installer(bundle(icd = "not json"), t).install()
        assertTrue(out is BundledDriverInstaller.Outcome.Rejected)
        assertFalse(File(t, GuestGpuEnv.PANVK_LIB).exists())
        assertFalse(File(t, GuestGpuEnv.PANVK_ICD_JSON).exists())
    }

    @Test fun incompleteBundleIsRejected() {
        val out = installer(mapOf(icdAsset to icdJson.toByteArray()), target()).install()
        assertTrue(out is BundledDriverInstaller.Outcome.Rejected)
    }

    private fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun withManifest(lib: ByteArray, icd: String = icdJson) =
        bundle(lib = lib, icd = icd) + (BundledDriverInstaller.MANIFEST to
            "lib=${lib.size} sha256=${sha256Hex(lib)}\nicd=${icd.toByteArray().size}\n".toByteArray())

    private fun installerCounting(assets: Map<String, ByteArray>, target: File, opened: MutableList<String>) =
        BundledDriverInstaller(
            assetNames = assets.keys.toList(),
            openAsset = { name -> opened += name; ByteArrayInputStream(assets.getValue(name)) },
            targetDir = target,
        )

    @Test fun manifestFastPathSkipsLibAssetOpen() {
        val t = target()
        val lib = elf(200)
        installer(withManifest(lib), t).install()
        val opened = mutableListOf<String>()
        val out = installerCounting(withManifest(lib), t, opened).install()
        assertEquals(BundledDriverInstaller.Outcome.Unchanged, out)
        assertFalse(opened.contains(GuestGpuEnv.PANVK_LIB))
        assertTrue(File(t, BundledDriverInstaller.MARKER).readText().contains("sha256=${sha256Hex(lib)}"))
    }

    @Test fun manifestShaChangeReinstallsSameSize() {
        val t = target()
        installer(withManifest(elf(200)), t).install()
        val newLib = elf(200).also { it[100] = 1 }
        val out = installer(withManifest(newLib), t).install()
        assertEquals(BundledDriverInstaller.Outcome.Installed((newLib.size + icdJsonRewrittenSize()).toLong(), replaced = true), out)
        assertArrayEquals(newLib, File(t, GuestGpuEnv.PANVK_LIB).readBytes())
    }

    @Test fun manifestReplacesStaleUserDriver() {
        val t = target()
        t.mkdirs()
        File(t, GuestGpuEnv.PANVK_LIB).writeBytes(elf(200).also { it[80] = 7 })
        File(t, GuestGpuEnv.PANVK_ICD_JSON).writeText(icdJson)
        File(t, BundledDriverInstaller.MARKER).writeText("source=user\n")
        val lib = elf(200)
        val out = installer(withManifest(lib), t).install()
        assertTrue(out is BundledDriverInstaller.Outcome.Installed)
        assertArrayEquals(lib, File(t, GuestGpuEnv.PANVK_LIB).readBytes())
    }

    @Test fun manifestMismatchingLibIsRejectedOnFreshTarget() {
        val t = target()
        val lied = bundle(lib = elf(300)) + (BundledDriverInstaller.MANIFEST to
            "lib=200 sha256=${sha256Hex(elf(200))}\nicd=1\n".toByteArray())
        val out = installer(lied, t).install()
        assertTrue(out is BundledDriverInstaller.Outcome.Rejected)
        assertFalse(File(t, GuestGpuEnv.PANVK_LIB).exists())
        assertFalse(File(t, BundledDriverInstaller.MARKER).exists())
    }

    @Test fun noManifestUsesLegacyPathOpensLib() {
        val t = target()
        installer(bundle(lib = elf(200)), t).install()
        val opened = mutableListOf<String>()
        val out = installerCounting(bundle(lib = elf(200)), t, opened).install()
        assertEquals(BundledDriverInstaller.Outcome.Unchanged, out)
        assertTrue(opened.contains(GuestGpuEnv.PANVK_LIB))
    }

    @Test fun describeNoneWhenMissingOrIncomplete() {
        val t = target()
        assertEquals("GPU_DRIVER source=none sha256=? path=${t.path}", BundledDriverInstaller.describe(t))
        t.mkdirs()
        File(t, GuestGpuEnv.PANVK_LIB).writeBytes(elf(128))
        assertEquals("GPU_DRIVER source=none sha256=? path=${t.path}", BundledDriverInstaller.describe(t))
        File(t, GuestGpuEnv.PANVK_LIB).delete()
        File(t, GuestGpuEnv.PANVK_ICD_JSON).writeText(icdJson)
        assertEquals("GPU_DRIVER source=none sha256=? path=${t.path}", BundledDriverInstaller.describe(t))
    }

    @Test fun describeBundledReportsSourceAndSha12() {
        val t = target()
        val lib = elf(240).also { it[64] = 0x5a }
        installer(withManifest(lib), t).install()
        assertEquals(
            "GPU_DRIVER source=bundled sha256=${sha256Hex(lib).take(12)} path=${t.path}",
            BundledDriverInstaller.describe(t),
        )
    }

    @Test fun describeUserMarkedAndLegacyUnmarkedReportUserAndSha12() {
        val t = target()
        t.mkdirs()
        val lib = elf(160).also { it[42] = 0x33 }
        File(t, GuestGpuEnv.PANVK_LIB).writeBytes(lib)
        File(t, GuestGpuEnv.PANVK_ICD_JSON).writeText(icdJson)
        val expected = "GPU_DRIVER source=user sha256=${sha256Hex(lib).take(12)} path=${t.path}"
        // Legacy unmarked dir (no .source file) counts as user-owned.
        assertEquals(expected, BundledDriverInstaller.describe(t))
        // Explicit source=user marker reports the same.
        File(t, BundledDriverInstaller.MARKER).writeText("source=user\n")
        assertEquals(expected, BundledDriverInstaller.describe(t))
    }

    /** Size of the ICD json after DriverImport rewrites library_path to the guest path. */
    private fun icdJsonRewrittenSize(): Int =
        (DriverImport.validateIcd(icdJson) as DriverImport.Result.Ok).value.toByteArray(Charsets.UTF_8).size
}
