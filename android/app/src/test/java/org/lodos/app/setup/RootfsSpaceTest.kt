// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import org.junit.Assert.*
import org.junit.Test

class RootfsSpaceTest {
    // Exact field shape emitted by scripts/make-rootfs-release.sh.
    private val generatedManifest = """
        {"arm64": {"url": "https://example.invalid/debian-trixie-arm64.tar.gz", "sha256": "${"a".repeat(64)}", "version": "debian-trixie-arm64", "size": 123456}} 
    """.trimIndent()

    @Test fun parsesGeneratedManifestSize() {
        val spec = HttpRootfsRepo.parseManifest(generatedManifest, "arm64")
        assertEquals(123456L, spec.sizeBytes)
        assertEquals("debian-trixie-arm64", spec.version)
    }

    @Test fun parsesLegacyManifestWithoutSize() {
        val spec = HttpRootfsRepo.parseManifest(
            """{"arm64":{"url":"https://example.invalid/rootfs","sha256":"${"b".repeat(64)}"}}""",
            "arm64"
        )
        assertNull(spec.sizeBytes)
    }

    @Test fun enoughSpacePasses() {
        assertTrue(RootfsSpace.check(100L, 100L, 400L).isSuccess)
    }

    @Test fun insufficientDownloadSpaceFailsClearly() {
        val failure = RootfsSpace.check(100L, 99L, 400L).exceptionOrNull()
        assertNotNull(failure)
        assertTrue(failure!!.message!!.contains("download"))
    }

    @Test fun insufficientExtractedSpaceFailsClearly() {
        val failure = RootfsSpace.check(100L, 100L, 399L).exceptionOrNull()
        assertNotNull(failure)
        assertTrue(failure!!.message!!.contains("install"))
    }

    @Test fun manifestSizeSuppliesProgressWhenResponseLengthMissing() {
        assertEquals(50, RootfsSpace.progressPercent(50, null, 100))
        assertEquals(25, RootfsSpace.progressPercent(25, 100, 200))
        assertNull(RootfsSpace.progressPercent(25, null, null))
    }
}
