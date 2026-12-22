// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import org.junit.Assert.*
import org.junit.Test

class RootfsManifestParseTest {
    private val sha = "a".repeat(64)
    private fun manifest(key: String = "arm64") = """{"$key":{"url":"https://downloads.example.org/rootfs.tar.gz","sha256":"$sha"}}"""

    @Test fun parsesValidManifest() {
        val result = HttpRootfsRepo.parseSpec(manifest(), "arm64", false)
        assertTrue(result.isSuccess)
        assertEquals(sha, result.getOrThrow().sha256)
    }

    @Test fun missingLiteKeyFallsBackToFullKey() {
        assertTrue(HttpRootfsRepo.parseSpec(manifest(), "arm64", true).isSuccess)
    }

    @Test fun rejectsPlaceholderHost() {
        val bad = manifest().replace("downloads.example.org", "example.invalid")
        assertTrue(HttpRootfsRepo.parseSpec(bad, "arm64", false).isFailure)
    }

    @Test fun rejectsBadSha() {
        val bad = manifest().replace(sha, "0")
        val result = HttpRootfsRepo.parseSpec(bad, "arm64", false)
        assertTrue(result.isFailure)
        assertTrue(result.exceptionOrNull()?.message.orEmpty().contains("SHA-256"))
    }

    @Test fun malformedJsonReturnsFailureWithoutThrowing() {
        val result = HttpRootfsRepo.parseSpec("{ definitely not json", "arm64", false)
        assertTrue(result.isFailure)
    }

    @Test fun plainHttpOnlyForTheLocalTestServer() {
        fun spec(url: String, allowLocal: Boolean) = HttpRootfsRepo.parseSpec(
            """{"arm64":{"url":"$url","sha256":"${"a".repeat(64)}","version":"x"}}""", "arm64", false, allowLocal)
        assertTrue(spec("http://127.0.0.1:8765/a.tar.gz", true).isSuccess)
        assertTrue(spec("http://127.0.0.1:8765/a.tar.gz", false).isFailure)
        assertTrue(spec("http://example.org/a.tar.gz", true).isFailure)
    }
}
