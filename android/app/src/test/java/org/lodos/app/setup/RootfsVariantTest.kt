// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import org.junit.Assert.assertEquals
import org.junit.Test

class RootfsVariantTest {
    private val manifest = """{"arm64":{"url":"https://example.invalid/full.tar.gz","sha256":"${"a".repeat(64)}"},"arm64-lite":{"url":"https://example.invalid/lite.tar.gz","sha256":"${"b".repeat(64)}","version":"debian-trixie-arm64-lite"}}"""

    @Test fun liteSelectsLiteKeyWhenPresent() {
        assertEquals("arm64-lite", HttpRootfsRepo.selectManifestKey(manifest, "arm64", true))
    }

    @Test fun liteFallsBackWhenVariantMissing() {
        assertEquals("arm64", HttpRootfsRepo.selectManifestKey("""{"arm64":{}}""", "arm64", true))
    }

    @Test fun fullSelectsArchitectureKey() {
        assertEquals("arm64", HttpRootfsRepo.selectManifestKey(manifest, "arm64", false))
    }

    @Test fun parsesLiteVariantUrlAndSha() {
        val key = HttpRootfsRepo.selectManifestKey(manifest, "arm64", true)
        val spec = HttpRootfsRepo.parseManifest(manifest, key)
        assertEquals("https://example.invalid/lite.tar.gz", spec.url)
        assertEquals("b".repeat(64), spec.sha256)
    }
}
