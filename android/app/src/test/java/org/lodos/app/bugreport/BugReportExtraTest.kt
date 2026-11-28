// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.charset.StandardCharsets
import java.util.zip.ZipFile

/** Cases ported from the T204 report/ package (merged into bugreport/ by T207). */
class BugReportExtraTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val info = linkedMapOf("model" to "POCO X7 Pro", "sdk" to "35")

    @Test
    fun tailAlignsToLineStart() {
        val data = "aaa\nbbb\nccc\n".toByteArray()
        assertEquals("ccc\n", String(BugReport.tail(data, 5), StandardCharsets.UTF_8))
        assertTrue(BugReport.tail(data, 100).contentEquals(data))
    }

    @Test
    fun largeLogKeepsTailAndIsCapped() {
        val log = tmp.newFile("big.log")
        log.writeText((1..200).joinToString("") { "line $it\n" })
        val data = String(BugReport.tailFile(log, 48), StandardCharsets.UTF_8)
        assertTrue("size ${data.toByteArray().size}", data.toByteArray().size <= 48)
        assertTrue(data.endsWith("line 200\n"))
        assertTrue(data.startsWith("line "))
        assertFalse(data.contains("line 1\n"))
    }

    @Test
    fun redactsBareSerialTokenAndKeepsShortTokens() {
        val r = Redactor.redact("device R58M123ABCD here, code ABC123")
        assertFalse("leaked serial in: $r", r.contains("R58M123ABCD"))
        assertTrue(r.contains("<serial>"))
        assertTrue("short token kept: $r", r.contains("ABC123"))
    }

    @Test
    fun readmeHintHasIssueLinkDeviceAndContents() {
        val readme = BugReport.buildReadme(info, listOf("session.log"))
        assertTrue(readme.contains("${BugReport.ISSUE_REPO_URL}/issues/new"))
        assertTrue(readme.contains("Device: POCO X7 Pro (SDK 35)"))
        assertTrue(readme.contains("- logs/session.log"))
        assertTrue(readme.contains("- ${BugReport.README_NAME}"))
    }

    @Test
    fun zipWithEmptyLogKeepsEntryAndReadme() {
        val zip = BugReport.writeZip(
            BugReport.Input(info, "state", "", listOf(tmp.newFile("empty.log")), 1_700_000_000_000L),
            tmp.newFolder("out"),
        )
        ZipFile(zip).use { zf ->
            assertTrue(zf.getEntry("logs/empty.log") != null)
            assertEquals(0L, zf.getEntry("logs/empty.log").size)
            assertTrue(zf.getEntry(BugReport.README_NAME) != null)
        }
    }
}
