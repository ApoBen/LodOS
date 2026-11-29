// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test

class DriverIndexTest {
    private val entry = DriverEntry(
        name = "panvk-mali-g720",
        file = "panvk-mali-g720-arm64.tar.gz",
        url = "https://example.com/drivers/panvk-mali-g720-arm64.tar.gz",
        sha256 = "a".repeat(64),
        size = 1234,
        libSha256 = "b".repeat(64),
        sourceRepo = "https://github.com/example/panvk",
        sourceCommit = "c".repeat(40),
        license = "MIT",
        arch = "arm64",
    )

    private fun driverJson(e: DriverEntry): String =
        """{"name":"${e.name}","file":"${e.file}","url":"${e.url}","sha256":"${e.sha256}","size":${e.size},"lib_sha256":"${e.libSha256}","source_repo":"${e.sourceRepo}","source_commit":"${e.sourceCommit}","license":"${e.license}","arch":"${e.arch}"}"""

    @Test fun parsesRealT208ShapedFixture() {
        val json = """{"schema":1,"drivers":[${driverJson(entry)}]}"""
        val parsed = DriverIndex.parse(json)
        assertTrue(parsed.isSuccess)
        assertEquals(listOf(entry), parsed.getOrThrow())
    }

    @Test fun rejectsSchemaOtherThanOne() {
        assertTrue(DriverIndex.parse("""{"schema":2,"drivers":[]}""").isFailure)
        assertTrue(DriverIndex.parse("""{"schema":0,"drivers":[]}""").isFailure)
    }

    @Test fun rejectsMissingDriversArray() {
        assertTrue(DriverIndex.parse("""{"schema":1}""").isFailure)
    }

    @Test fun skipsEntriesMissingRequiredKeys() {
        val json = """{"schema":1,"drivers":[${driverJson(entry)},{"name":"no-file","url":"https://x/y","size":1}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun skipsNonHttpsUrls() {
        val http = entry.copy(url = "http://example.com/d.tar.gz")
        val json = """{"schema":1,"drivers":[${driverJson(entry)},${driverJson(http)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun skipsInvalidSha256OrLibSha256() {
        val bad = entry.copy(sha256 = "zzz")
        val bad2 = entry.copy(libSha256 = "b".repeat(63))
        val json = """{"schema":1,"drivers":[${driverJson(entry)},${driverJson(bad)},${driverJson(bad2)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun skipsNonPositiveSize() {
        val zero = entry.copy(size = 0)
        val neg = entry.copy(size = -5)
        val json = """{"schema":1,"drivers":[${driverJson(entry)},${driverJson(zero)},${driverJson(neg)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun pickMatchesArm64AndGpuClassPrefix() {
        assertEquals(entry, DriverIndex.pick(listOf(entry), "arm64", "Mali"))
        assertEquals(entry, DriverIndex.pick(listOf(entry), "aarch64", "mali"))
    }

    @Test fun pickReturnsNullForWrongArchOrGpuClass() {
        val entries = listOf(entry)
        assertNull(DriverIndex.pick(entries, "x86_64", "Mali"))
        assertNull(DriverIndex.pick(entries, "arm64", "other"))
    }

    @Test fun pickMatchesAdrenoPrefixOnAArch64() {
        val t = entry.copy(name = "turnip-adreno-740", arch = "aarch64")
        assertEquals(t, DriverIndex.pick(listOf(entry, t), "aarch64", "Adreno"))
    }

    @Test fun pickReturnsNullWhenEmpty() {
        assertNull(DriverIndex.pick(emptyList(), "arm64", "Mali"))
    }
}
