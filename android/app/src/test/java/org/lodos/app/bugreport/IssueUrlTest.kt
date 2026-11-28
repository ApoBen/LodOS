// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.URLDecoder

class IssueUrlTest {
    private fun decodedBody(url: String): String =
        URLDecoder.decode(url.substringAfter("&body="), "UTF-8")

    @Test fun usesPublicRepositoryPrefix() {
        assertTrue(BugReport.issueUrl("Bug: test", "body").startsWith("https://github.com/ApoBen/LodOS/issues/new?"))
    }

    @Test fun shortBodyIsUnchanged() {
        val body = "first line\nsecond line"
        assertEquals(body, decodedBody(BugReport.issueUrl("Bug: test", body)))
    }

    @Test fun veryLongBodyFitsUrlCapAndMarksTruncation() {
        val body = (1..5000).joinToString("\n") { "line $it: ${"x".repeat(10)}" }
        val url = BugReport.issueUrl("Bug: test", body)
        assertTrue(url.length <= 7000)
        assertTrue(decodedBody(url).contains("[truncated - full report attached as file]"))
    }

    @Test fun redactsEmailBeforePuttingBodyInUrl() {
        val url = BugReport.issueUrl("Bug: test", "please contact private.user@example.com")
        val body = decodedBody(url)
        assertTrue(body.contains("<email>"))
        assertFalse(body.contains("private.user@example.com"))
    }
}
