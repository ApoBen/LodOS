// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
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
        // Byte-for-byte shape of scripts/make-driver-index.py output:
        // json.dump(sort_keys=True, indent=1), keys sorted at every level.
        val json = """
            {
             "drivers": [
              {
               "arch": "arm64",
               "file": "panvk-mali-g720-arm64.tar.gz",
               "lib_sha256": "${"b".repeat(64)}",
               "license": "MIT",
               "name": "panvk-mali-g720",
               "sha256": "${"a".repeat(64)}",
               "size": 1234,
               "source_commit": "${"c".repeat(40)}",
               "source_repo": "https://github.com/example/panvk",
               "url": "https://github.com/ApoBen/LodOS/releases/download/drivers/panvk-mali-g720-arm64.tar.gz"
              },
              {
               "arch": "aarch64",
               "file": "turnip-adreno-740-aarch64.tar.gz",
               "lib_sha256": "${"d".repeat(64)}",
               "license": "MIT",
               "name": "turnip-adreno-740",
               "sha256": "${"e".repeat(64)}",
               "size": 5678,
               "source_commit": "${"f".repeat(40)}",
               "source_repo": "https://github.com/example/turnip",
               "url": "https://github.com/ApoBen/LodOS/releases/download/drivers/turnip-adreno-740-aarch64.tar.gz"
              }
             ],
             "schema": 1
            }
        """.trimIndent()
        val parsed = DriverIndex.parse(json).getOrThrow()
        assertEquals(2, parsed.size)
        assertEquals("panvk-mali-g720", parsed[0].name)
        assertEquals(1234L, parsed[0].size)
        assertEquals("a".repeat(64), parsed[0].sha256)
        assertEquals("b".repeat(64), parsed[0].libSha256)
        assertEquals("turnip-adreno-740", parsed[1].name)
        assertEquals("aarch64", parsed[1].arch)
    }

    @Test fun roundTripsAllFields() {
        val json = """{"schema":1,"drivers":[${driverJson(entry)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun rejectsSchemaOtherThanOne() {
        assertTrue(DriverIndex.parse("""{"schema":2,"drivers":[]}""").isFailure)
        assertTrue(DriverIndex.parse("""{"schema":0,"drivers":[]}""").isFailure)
        assertTrue(DriverIndex.parse("""{"drivers":[]}""").isFailure)
    }

    @Test fun rejectsMissingDriversArray() {
        assertTrue(DriverIndex.parse("""{"schema":1}""").isFailure)
        assertTrue(DriverIndex.parse("""{"schema":1,"drivers":{}}""").isFailure)
    }

    @Test fun rejectsMalformedJson() {
        assertTrue(DriverIndex.parse("not json").isFailure)
    }

    @Test fun skipsEntriesMissingRequiredKeys() {
        val json = """{"schema":1,"drivers":[${driverJson(entry)},{"name":"no-file","url":"https://x/y","size":1}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun skipsNonObjectEntries() {
        val json = """{"schema":1,"drivers":[42,"nope",${driverJson(entry)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun skipsNonHttpsUrls() {
        val http = entry.copy(url = "http://example.com/d.tar.gz")
        val ftp = entry.copy(url = "ftp://example.com/d.tar.gz")
        val json = """{"schema":1,"drivers":[${driverJson(entry)},${driverJson(http)},${driverJson(ftp)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun skipsInvalidSha256OrLibSha256() {
        val bad = entry.copy(sha256 = "zzz")
        val shortLib = entry.copy(libSha256 = "b".repeat(63))
        val json = """{"schema":1,"drivers":[${driverJson(entry)},${driverJson(bad)},${driverJson(shortLib)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun acceptsUppercaseHexSha256() {
        val upper = entry.copy(sha256 = "A".repeat(64), libSha256 = "B".repeat(64))
        val json = """{"schema":1,"drivers":[${driverJson(upper)}]}"""
        assertEquals(listOf(upper), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun skipsNonPositiveSize() {
        val zero = entry.copy(size = 0)
        val neg = entry.copy(size = -5)
        val json = """{"schema":1,"drivers":[${driverJson(entry)},${driverJson(zero)},${driverJson(neg)}]}"""
        assertEquals(listOf(entry), DriverIndex.parse(json).getOrThrow())
    }

    @Test fun pickMatchesArm64AndAarch64Equivalently() {
        assertEquals(entry, DriverIndex.pick(listOf(entry), "arm64", "Mali"))
        assertEquals(entry, DriverIndex.pick(listOf(entry), "aarch64", "mali"))
        val aarch = entry.copy(arch = "aarch64")
        assertEquals(aarch, DriverIndex.pick(listOf(aarch), "arm64", "Mali"))
    }

    @Test fun pickReturnsNullForWrongArchOrGpuClass() {
        val entries = listOf(entry)
        assertNull(DriverIndex.pick(entries, "x86_64", "Mali"))
        assertNull(DriverIndex.pick(entries, "arm64", "other"))
        assertNull(DriverIndex.pick(entries, "arm64", "Adreno"))
    }

    @Test fun pickMatchesAdrenoPrefixOnAArch64() {
        val t = entry.copy(name = "turnip-adreno-740", arch = "aarch64")
        assertEquals(t, DriverIndex.pick(listOf(entry, t), "aarch64", "Adreno"))
        assertEquals(t, DriverIndex.pick(listOf(entry, t), "arm64", "adreno"))
    }

    @Test fun pickReturnsNullWhenEmpty() {
        assertNull(DriverIndex.pick(emptyList(), "arm64", "Mali"))
        assertNull(DriverIndex.pick(listOf(entry), "arm64", "none"))
    }
}
